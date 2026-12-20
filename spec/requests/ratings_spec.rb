require "rails_helper"

RSpec.describe "Ratings", type: :request do
  let!(:title) { create(:title_basic, tconst: "tt0118799", original_title: "La vita è bella", start_year: 1997) }

  def upload(content)
    file = Rack::Test::UploadedFile.new(StringIO.new(content), "text/csv", original_filename: "ratings.csv")
    post import_ratings_path, params: { file: file }
    follow_redirect!
  end

  describe "rating a title" do
    it "adds, changes and removes a rating" do
      put rating_path("tt0118799"), params: { rating: 8 }, as: :json
      expect(response).to have_http_status(:no_content)
      expect(MyRating.find("tt0118799").rating).to eq(8)

      put rating_path("tt0118799"), params: { rating: 9 }, as: :json
      expect(MyRating.find("tt0118799").rating).to eq(9)

      delete rating_path("tt0118799")
      expect(MyRating.count).to eq(0)
    end

    it "rejects invalid ratings and unknown titles" do
      [0, 11, "7.5", "abc", nil].each do |rating|
        put rating_path("tt0118799"), params: { rating: rating }, as: :json
        expect(response).to have_http_status(:unprocessable_entity)
      end
      put rating_path("tt9999999"), params: { rating: 8 }, as: :json
      expect(response).to have_http_status(:not_found)
      expect(MyRating.count).to eq(0)
    end

    it "requires a CSRF token" do
      ActionController::Base.allow_forgery_protection = true
      put rating_path("tt0118799"), params: { rating: 8 }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(MyRating.count).to eq(0)
    ensure
      ActionController::Base.allow_forgery_protection = false
    end

    it "offers a picker in the title lists" do
      create(:my_rating, tconst: "tt0118799", rating: 9)
      get titles_path, params: { title_type: "movie", show_already_watched: "yes", show_wip: "yes" }

      expect(response.body).to include('data-url="/ratings/tt0118799"', 'data-saved="9"')
    end
  end

  describe "the ratings page" do
    it "finds titles by name or IMDb link" do
      ["vita è", "https://www.imdb.com/title/tt0118799/?ref_=x"].each do |query|
        get ratings_path, params: { q: query }
        expect(response.body).to include("La vita è bella")
      end
      get ratings_path, params: { q: "missing" }
      expect(response.body).to include("Nothing found")
    end

    it "lists ratings, including those of unknown titles" do
      create(:my_rating, tconst: "tt7777777")
      get ratings_path
      expect(response.body).to include("1–1 of 1 ratings", "tt7777777")
    end
  end

  describe "pagination" do
    before do
      stub_const("RatingsController::PER_PAGE", 2)
      (1..5).each { |i| create(:my_rating, tconst: "tt000000#{i}", updated_at: i.days.ago) }
    end

    def listed(**params)
      get ratings_path, params: params
      response.body.scan(%r{data-url="/ratings/(tt\d+)"}).flatten
    end

    it "goes through all ratings, most recent first" do
      expect(listed).to eq(%w[tt0000001 tt0000002])
      expect(listed(page: 2)).to eq(%w[tt0000003 tt0000004])
      expect(listed(page: 3)).to eq(%w[tt0000005])
      expect(response.body).to include("5–5 of 5 ratings", 'href="/ratings?page=2#all"')
    end

    it "falls back to an existing page" do
      expect(listed(page: 99)).to eq(%w[tt0000005])
      expect(listed(page: "abc")).to eq(%w[tt0000001 tt0000002])
    end
  end

  describe "sorting" do
    before do
      [["tt0000001", "banana", 1990, 7], ["tt0000002", "Apple", 2010, 9], ["tt0000003", "Cherry", nil, 8]].each do |id, name, year, rating|
        create(:title_basic, tconst: id, original_title: name, start_year: year)
        create(:title_rating, tconst: id, average_rating: rating - 2)
        create(:my_rating, tconst: id, rating: rating, updated_at: rating.days.ago)
      end
    end

    def order(selector = "All ratings", **params)
      get ratings_path, params: params
      results, all = response.body.split("All ratings</h2>")
      (selector == "results" ? results : all).scan(%r{data-url="/ratings/tt000000(\d)"}).flatten.join
    end

    it "sorts the full list by any column, with unknown years last" do
      expect(order).to eq("132")
      expect(order(sort: "title")).to eq("213")
      expect(order(sort: "title", sort_direction: "desc")).to eq("312")
      expect(order(sort: "year")).to eq("123")
      expect(order(sort: "year", sort_direction: "desc")).to eq("213")
      expect(order(sort: "my_rating", sort_direction: "desc")).to eq("231")
      expect(order(sort: "tconst; DROP TABLE my_ratings", sort_direction: "x")).to eq("132")
    end

    it "sorts the search results by any column, independently" do
      create(:title_basic, tconst: "tt0000004", original_title: "Avocado", title_type: "short", start_year: 2000)
      TitleBasic.where("tconst < 'tt0000005'").update_all("original_title = 'xx ' || original_title")
      search = ->(**params) { order("results", q: "xx", **params) }
      expect(search.call(results_sort: "title")).to eq("2413")
      expect(search.call(results_sort: "type", results_sort_direction: "desc")[0]).to eq("4")
      expect(search.call(results_sort: "year")).to eq("1423")
      expect(search.call(results_sort: "imdb_rating", results_sort_direction: "desc")).to eq("2314")
      expect(search.call(results_sort: "my_rating")).to eq("1324")
      expect(order(q: "xx", results_sort: "year")).to eq("132")
    end

    it "keeps the search and the sort in the links" do
      stub_const("RatingsController::PER_PAGE", 2)
      get ratings_path, params: { q: "banana", sort: "title", sort_direction: "asc", page: 2 }
      links = response.body.scan(/href="([^"]+)"/).flatten.map { |href| CGI.unescapeHTML(href) }

      expect(links).to include(
        "/ratings?page=1&q=banana&sort=title&sort_direction=asc#all",
        "/ratings?q=banana&sort=title&sort_direction=desc#all",
        "/ratings?q=banana&sort=year&sort_direction=asc#all",
        "/ratings?q=banana#all"
      )
    end
  end

  describe "import and export" do
    it "keeps the most recent rating and never removes any" do
      create(:my_rating, tconst: "tt0000001", rating: 5, updated_at: "2026-10-26 03:05")
      create(:my_rating, tconst: "tt0000002", rating: 5, updated_at: "2026-12-01")
      create(:my_rating, tconst: "tt0000003", rating: 5, updated_at: "2026-12-01")
      create(:my_rating, tconst: "tt0000004", rating: 5)

      upload("\uFEFFConst,Your Rating,Date Rated,Title\n" \
             "tt0000001,6,2026-11-05,Changed on IMDb after the last scrape\n" \
             "tt0000002,7,2026-11-01,Older in file\n" \
             "tt0000003,8,2026-12-15,Newer in file\n" \
             "tt0118799,9,2026-11-20,\"La vita, è bella\"\n" \
             "tt0000009,,2026-11-20,Not rated\n")

      expect(MyRating.order(:tconst).pluck(:tconst, :rating))
        .to eq([["tt0000001", 6], ["tt0000002", 5], ["tt0000003", 8], ["tt0000004", 5], ["tt0118799", 9]])
      expect(response.body).to include("1 added, 2 changed, 1 already up to date. 1 rows skipped")
    end

    it "rejects files that are not a ratings export" do
      upload("a,b\n1,2\n")
      expect(response.body).to include("not an IMDb ratings export")
      upload("Const,Your Rating\n\"tt1,2\n")
      expect(response.body).to include("not a valid CSV")
    end

    it "exports a file that can be imported back" do
      create(:my_rating, tconst: "tt0118799", rating: 9, updated_at: "2026-11-20")
      create(:my_rating, tconst: "tt0000001", rating: 4, updated_at: "2026-10-26")
      get ratings_path(format: :csv)
      exported = response.body
      before = MyRating.order(:tconst).pluck(:tconst, :rating, :updated_at)
      MyRating.delete_all

      upload(exported)

      expect(MyRating.order(:tconst).pluck(:tconst, :rating, :updated_at)).to eq(before)
    end
  end
end
