require "rails_helper"

RSpec.describe "Favorites", type: :request do
  def stub_tmdb(path, body, status: 200)
    stub_request(:get, %r{\Ahttps://api\.themoviedb\.org/3#{path}})
      .to_return(status: status, body: body.to_json, headers: { "Content-Type" => "application/json" })
  end

  around do |example|
    key = ENV["TMDB_API_KEY"]
    ENV["TMDB_API_KEY"] = "test"
    example.run
  ensure
    ENV["TMDB_API_KEY"] = key
  end

  describe "finding people" do
    it "searches by name" do
      stub_tmdb("/search/person", { results: [{ id: 1397778, name: "Anya Taylor-Joy", known_for_department: "Acting", known_for: [{ title: "The Witch" }] }] })
      get favorites_path, params: { q: "anya taylor", new_role: "actor" }

      expect(response.body).to include("Anya Taylor-Joy", "The Witch", "Add as actor")
    end

    it "searches by IMDb link" do
      request = stub_tmdb("/find/nm5896355", { person_results: [{ id: 1397778, name: "Anya Taylor-Joy" }] })
      get favorites_path, params: { q: "https://www.imdb.com/name/nm5896355/" }

      expect(request).to have_been_requested
      expect(response.body).to include("Anya Taylor-Joy")
    end

    it "still shows the favourites when TMDB is down" do
      create(:my_preference, primary_name: "Jane Doe")
      stub_request(:get, /themoviedb/).to_timeout
      get favorites_path, params: { q: "someone" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("be reached right now", "Jane Doe")
    end
  end

  describe "adding and removing" do
    it "adds a person with their IMDb ID, once per role" do
      stub_tmdb("/person/1397778", { id: 1397778, name: "Anya Taylor-Joy", imdb_id: "nm5896355" })
      2.times { post favorites_path, params: { tmdb_id: 1397778, role: "actor" } }
      follow_redirect!

      expect(response.body).to include("already a favourite actor")
      expect(MyPreference.pluck(:nconst, :primary_name, :category)).to eq([["nm5896355", "Anya Taylor-Joy", "actor"]])
    end

    it "refuses people without an IMDb ID, unknown people and unknown roles" do
      stub_tmdb("/person/1", { id: 1, name: "Nobody", imdb_id: nil })
      stub_tmdb("/person/2", {}, status: 404)
      post favorites_path, params: { tmdb_id: 1, role: "actor" }
      post favorites_path, params: { tmdb_id: 2, role: "actor" }
      post favorites_path, params: { tmdb_id: 1, role: "king" }

      expect(MyPreference.count).to eq(0)
      expect(response).to redirect_to(favorites_path)
    end

    it "removes one role only" do
      create(:my_preference, nconst: "nm0000001", category: "actor")
      create(:my_preference, nconst: "nm0000001", category: "director")
      create(:my_preference, nconst: "nm0000002", category: "actor")
      delete favorite_path("nm0000001", role: "actor")

      expect(MyPreference.order(:nconst).pluck(:nconst, :category)).to eq([%w[nm0000001 director], %w[nm0000002 actor]])
    end
  end

  describe "importing" do
    def upload(content, role: "actor")
      file = Rack::Test::UploadedFile.new(StringIO.new(content), "text/csv", original_filename: "list.csv")
      post import_favorites_path, params: { file: file, role: role }
      follow_redirect!
    end

    it "adds people from an IMDb list with the chosen role, keeping existing ones" do
      create(:my_preference, nconst: "nm0000001", primary_name: "Old Name", category: "director")
      upload("\uFEFFPosition,Const,Created,Modified,Description,Name,Known For\n" \
             "1,nm0000001,2025-01-01,2025-01-01,,New Name,X\n" \
             "2,nm0000002,2025-01-01,2025-01-01,,\"Doe, Jane\",Y\n" \
             "3,tt0000003,2025-01-01,2025-01-01,,A Title,Z\n", role: "director")

      expect(response.body).to include("1 added, 1 already favourites. 1 rows skipped")
      expect(MyPreference.order(:nconst).pluck(:nconst, :primary_name, :category))
        .to eq([["nm0000001", "Old Name", "director"], ["nm0000002", "Doe, Jane", "director"]])
    end

    it "restores a backup, with its own roles" do
      create(:my_preference, nconst: "nm0000001", category: "actor")
      create(:my_preference, nconst: "nm0000001", category: "writer")
      before = MyPreference.order(:category).pluck(:nconst, :primary_name, :category)
      backup = FavoritesCsv.export
      MyPreference.delete_all

      upload(backup, role: "composer")

      expect(MyPreference.order(:category).pluck(:nconst, :primary_name, :category)).to eq(before)
    end

    it "rejects other files" do
      upload("Const,Your Rating\ntt0000001,8\n")
      expect(response.body).to include("This is not a list of people")
      expect(MyPreference.count).to eq(0)
    end
  end

  describe "the list" do
    before do
      create(:my_preference, nconst: "nm1", primary_name: "bob", category: "actor")
      create(:my_preference, nconst: "nm2", primary_name: "Alice", category: "writer")
      create(:my_preference, nconst: "nm3", primary_name: "Carol", category: "director")
    end

    def listed(**params)
      get favorites_path, params: params
      response.body.scan(/aria-label="Remove (\w+)"/).flatten.join(" ")
    end

    it "sorts and filters" do
      expect(listed).to eq("Alice bob Carol")
      expect(listed(sort: "name", sort_direction: "desc")).to eq("Carol bob Alice")
      expect(listed(sort: "role")).to eq("bob Carol Alice")
      expect(listed(role: "actor")).to eq("bob")
      expect(listed(name: "car")).to eq("Carol")
    end

    it "exports to CSV" do
      get favorites_path(format: :csv)
      expect(response.body).to include("Const,Name,Role", "nm2,Alice,writer")
    end
  end
end
