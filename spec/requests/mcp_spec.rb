require "rails_helper"

RSpec.describe "MCP server", type: :request do
  def rpc(method, params = {}, headers: {})
    post "/mcp",
         params: { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }.merge(headers)
    JSON.parse(response.body)
  end

  def call_tool(name, **arguments)
    result = rpc("tools/call", { name: name, arguments: arguments }).fetch("result")
    @tool_error = result["isError"]
    JSON.parse(result["content"].first["text"])
  end

  def found(**arguments)
    call_tool("search_titles", **arguments)["titles"].map { |title| title["title"] }
  end

  def add_title(name, rating: 7.0, votes: 10_000, **attributes)
    create(:title_basic, original_title: name, **attributes).tap do |title|
      create(:title_rating, tconst: title.tconst, average_rating: rating, num_votes: votes) if rating
    end
  end

  describe "protocol" do
    it "initializes" do
      result = rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "spec", version: "1" } })

      expect(response).to have_http_status(:ok)
      expect(result.dig("result", "serverInfo", "name")).to eq("theprompter")
    end

    it "lists only read-only tools" do
      tools = rpc("tools/list").dig("result", "tools")

      expect(tools.map { |tool| tool["name"] })
        .to contain_exactly("search_titles", "find_title", "get_title", "get_taste_profile", "data_status")
      expect(tools.map { |tool| tool.dig("annotations", "readOnlyHint") }).to all(be(true))
    end

    it "is reachable under any host name" do
      rpc("tools/list", headers: { "Host" => "theprompter.local:3000" })

      expect(response).to have_http_status(:ok)
    end
  end

  describe "read-only enforcement" do
    it "makes PostgreSQL reject writes made by a tool" do
      tool = Class.new(PrompterMcp::BaseTool) do
        def self.run
          BlacklistedTitle.create!(tconst: "tt9999999")
        end
      end

      expect { tool.call }.to raise_error(ActiveRecord::StatementInvalid, /read-only transaction/)
      expect(BlacklistedTitle.count).to eq(0)
    end
  end

  describe "search_titles" do
    it "returns released, unseen movies, best rated first" do
      add_title("Good", rating: 7.0)
      add_title("Great", rating: 9.0)
      add_title("A Show", title_type: "tvSeries")
      add_title("Unreleased", start_year: Date.current.year + 1)
      add_title("A Documentary", genres: "Documentary")
      seen = add_title("Seen")
      create(:my_rating, tconst: seen.tconst)
      hidden = add_title("Blacklisted")
      create(:blacklisted_title, tconst: hidden.tconst)

      expect(found).to eq(%w[Great Good])
      expect(found(watched: "only")).to eq(["Seen"])
      expect(found(unreleased: "only")).to eq(["Unreleased"])
      expect(found(genres: ["documentary"])).to eq(["A Documentary"])
    end

    it "includes titles without votes among the unreleased ones" do
      add_title("Announced", rating: nil, start_year: Date.current.year + 1)

      expect(found(unreleased: "only")).to eq(["Announced"])
    end

    it "filters by genre, runtime and open-ended years" do
      add_title("Short Comedy", genres: "Comedy,Sci-Fi", runtime_minutes: 90, start_year: 2010)
      add_title("Long Comedy", genres: "Comedy", runtime_minutes: 180, start_year: 2020)

      expect(found(genres: %w[comedy sci-fi])).to eq(["Short Comedy"])
      expect(found(exclude_genres: ["Sci-Fi"])).to eq(["Long Comedy"])
      expect(found(max_runtime: 120)).to eq(["Short Comedy"])
      expect(found(start_year: 2015)).to eq(["Long Comedy"])
      expect(found(end_year: 2015)).to eq(["Short Comedy"])
    end

    it "filters by award" do
      winner = add_title("Winner")
      TitleAward.create!(tconst: winner.tconst, cannes_palme_dor: true)
      add_title("Loser")

      expect(found(awards: ["any"])).to eq(["Winner"])
      expect(found(awards: ["cannes_palme_dor"])).to eq(["Winner"])
      expect(found(awards: ["oscar_best_picture"])).to be_empty
    end

    it "filters by favorite person and names them" do
      title = add_title("Arrival")
      add_title("Other")
      create(:my_preference, :director, nconst: "nm0898288", primary_name: "Denis Villeneuve")
      create(:title_principal, :director, tconst: title.tconst, nconst: "nm0898288")

      result = call_tool("search_titles", person: "villeneuve")

      expect(result["titles"].map { |t| t["title"] }).to eq(["Arrival"])
      expect(result["titles"].first["favorite_people"]).to eq(["Denis Villeneuve (director)"])
      expect(found(person: "nm0898288")).to eq(["Arrival"])
      expect(found(has_favorite_people: false)).to eq(["Other"])
    end

    it "explains that other people's names are unknown" do
      result = call_tool("search_titles", person: "Nobody")

      expect(@tool_error).to be(true)
      expect(result["error"]).to include("not among the user's favorite people")
    end

    it "lists a title present in several Plex libraries once" do
      title = add_title("Twice")
      create(:plex_library_item, tconst: title.tconst, library_name: "Movies", collections: "One")
      create(:plex_library_item, tconst: title.tconst, library_name: "4K", collections: "Two")
      add_title("Absent")

      result = call_tool("search_titles", in_plex: true)

      expect(result["titles"].size).to eq(1)
      expect(result["titles"].first).to include("title" => "Twice", "in_plex" => true, "plex_collections" => "One, Two")
      expect(found(in_plex: false)).to eq(["Absent"])
    end

    it "applies language and region to TV shows" do
      show = add_title("Gomorra", title_type: "tvSeries")
      add_title("Other Show", title_type: "tvSeries")
      TitleTvTmdb.create!(tconst: show.tconst, languages: "en, it", production_region: "Latin Europe")

      expect(found(title_type: "tvSeries", language: "IT")).to eq(["Gomorra"])
      expect(found(title_type: "tvSeries", production_regions: ["Latin Europe"])).to eq(["Gomorra"])
    end

    it "treats a show of the current year as released once it has aired" do
      show = add_title("New Show", title_type: "tvSeries", start_year: Date.current.year)
      TitleTvTmdb.create!(tconst: show.tconst, last_air_date: Date.yesterday)

      expect(found(title_type: "tvSeries")).to eq(["New Show"])
    end

    it "limits results and says when there are more" do
      3.times { |i| add_title("Movie #{i}") }

      expect(call_tool("search_titles", limit: 2)).to include("count" => 2, "more_available" => true)
      expect(call_tool("search_titles", limit: 3)).to include("count" => 3, "more_available" => false)
    end

    it "rejects unknown arguments" do
      result = rpc("tools/call", { name: "search_titles", arguments: { colour: "red" } })["result"]

      expect(result["isError"]).to be(true)
    end
  end

  describe "find_title" do
    it "puts exact matches first, then popular ones" do
      add_title("Dune", votes: 10)
      add_title("Dune: Part Two", votes: 900_000)
      add_title("Dunes of Sand", votes: 500)

      expect(call_tool("find_title", name: "dune")["titles"].map { |t| t["title"] })
        .to eq(["Dune", "Dune: Part Two", "Dunes of Sand"])
    end

    it "does not treat the name as a pattern" do
      add_title("Anything")

      expect(call_tool("find_title", name: "%%")["count"]).to eq(0)
    end
  end

  describe "get_title" do
    it "returns the details, accepting an IMDb URL" do
      title = add_title("La vita è bella", genres: "Comedy,Drama", rating: 8.6)
      create(:my_rating, tconst: title.tconst, rating: 10)
      create(:plex_library_item, tconst: title.tconst, library_name: "Movies")
      create(:title_principal, :director, tconst: title.tconst, nconst: "nm0000905")
      TitleMovieTmdb.create!(tconst: title.tconst, theater_air_date_it: Date.new(1997, 12, 20), languages: "it")

      result = call_tool("get_title", tconst: "https://www.imdb.com/title/#{title.tconst}/")

      expect(result).to include(
        "title" => "La vita è bella", "imdb_rating" => 8.6, "my_rating" => 10, "in_plex" => true, "blacklisted" => false,
        "italian_theatrical_release" => "1997-12-20", "other_people" => { "director" => ["nm0000905"] }
      )
    end

    it "reports unknown titles" do
      expect(call_tool("get_title", tconst: "tt404")["error"]).to include("not in the database")
      expect(call_tool("get_title", tconst: "Dune")["error"]).to include("find_title")
    end
  end

  describe "get_taste_profile" do
    it "summarizes ratings by genre, decade and person" do
      create(:my_preference, :director, nconst: "nm1", primary_name: "Jane Doe")
      [["Drama,War", 9], ["Drama", 7]].each do |genres, my_rating|
        title = add_title("T", genres: genres, rating: 6.0, start_year: 1995)
        create(:my_rating, tconst: title.tconst, rating: my_rating)
        create(:title_principal, :director, tconst: title.tconst, ordering: 1, nconst: "nm1")
        create(:title_principal, :writer, tconst: title.tconst, ordering: 2, nconst: "nm1")
      end

      result = call_tool("get_taste_profile", min_titles: 2)

      expect(result).to include("rated_titles" => 2, "average_rating" => 8.0, "rating_distribution" => { "7" => 1, "9" => 1 })
      expect(result["by_genre"]).to eq([{ "name" => "Drama", "titles" => 2, "my_average" => 8.0, "vs_imdb" => 2.0 }])
      expect(result["by_decade"].first["name"]).to eq(1990)
      expect(result["favorite_people_rated_highest"])
        .to eq([{ "name" => "Jane Doe", "nconst" => "nm1", "favorite_as" => ["director"], "titles" => 2, "my_average" => 8.0 }])
    end

    it "works without any rating" do
      expect(call_tool("get_taste_profile")["rated_titles"]).to eq(0)
    end
  end

  describe "data_status" do
    it "reports jobs and row counts" do
      Setting.job_started!("import_orchestrator")
      create(:my_rating)

      result = call_tool("data_status")

      expect(result["jobs"].first).to include("name" => "import_orchestrator", "status" => "running")
      expect(result.dig("personal_data", "my_ratings", "rows")).to eq(1)
      expect(result.dig("tmdb", "movies", "rows")).to eq(0)
    end
  end
end
