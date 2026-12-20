require "rails_helper"

RSpec.describe "Blacklist", type: :request do
  before do
    create(:title_basic, tconst: "tt0000001", original_title: "banana", start_year: 2010)
    create(:title_basic, tconst: "tt0000002", original_title: "Apple", start_year: 2000, title_type: "tvSeries")
    create(:title_rating, tconst: "tt0000001", average_rating: 5)
    create(:title_rating, tconst: "tt0000002", average_rating: 9)
  end

  def hidden
    BlacklistedTitle.order(:tconst).pluck(:tconst)
  end

  def listed(**params)
    get blacklisted_titles_path, params: params
    response.body.split("hidden titles").last.scan(%r{data-url="/blacklist/(tt\d+)"}).flatten
  end

  describe "hiding a title" do
    it "removes it from the searches until it is shown again" do
      search = -> { get titles_path, params: { title_type: "movie" }; response.body.include?("banana") }
      expect(search.call).to be(true)

      2.times { put blacklisted_title_path("tt0000001") }
      expect(response).to have_http_status(:no_content)
      expect(hidden).to eq(["tt0000001"])
      expect(search.call).to be(false)

      delete blacklisted_title_path("tt0000001")
      expect(hidden).to be_empty
      expect(search.call).to be(true)
    end

    it "refuses unknown titles" do
      put blacklisted_title_path("tt9999999")
      expect(response).to have_http_status(:not_found)
    end

    it "requires a CSRF token" do
      ActionController::Base.allow_forgery_protection = true
      put blacklisted_title_path("tt0000001")
      expect(hidden).to be_empty
    ensure
      ActionController::Base.allow_forgery_protection = false
    end
  end

  describe "the page" do
    it "finds titles and shows whether they are hidden" do
      create(:blacklisted_title, tconst: "tt0000001")
      get blacklisted_titles_path, params: { q: "a" * 2 }
      expect(response.body).to include("Nothing found")
      get blacklisted_titles_path, params: { q: "apple" }
      expect(response.body).to include('data-url="/blacklist/tt0000002" data-hidden="false"', 'data-url="/blacklist/tt0000001" data-hidden="true"')
    end

    it "sorts and filters, including titles missing from the database" do
      %w[tt0000001 tt0000002 tt7777777].each { |id| create(:blacklisted_title, tconst: id) }

      expect(listed).to eq(%w[tt0000002 tt0000001 tt7777777])
      expect(listed(sort: "title", sort_direction: "desc")).to eq(%w[tt7777777 tt0000001 tt0000002])
      expect(listed(sort: "type")).to eq(%w[tt0000001 tt0000002 tt7777777])
      expect(listed(sort: "year")).to eq(%w[tt0000002 tt0000001 tt7777777])
      expect(listed(sort: "imdb_rating", sort_direction: "desc")).to eq(%w[tt0000002 tt0000001 tt7777777])
      expect(listed(type: "movie")).to eq(%w[tt0000001])
      expect(listed(name: "app")).to eq(%w[tt0000002])
    end
  end

  describe "import and export" do
    def upload(content)
      file = Rack::Test::UploadedFile.new(StringIO.new(content), "text/csv", original_filename: "list.csv")
      post import_blacklisted_titles_path, params: { file: file }
      follow_redirect!
    end

    it "adds titles from an IMDb list" do
      create(:blacklisted_title, tconst: "tt0000001")
      upload("Position,Const,Title,Your Rating,Date Rated\n1,tt0000001,banana,,\n2,tt0000002,Apple,,\n3,nm0000003,Someone,,\n")

      expect(hidden).to eq(%w[tt0000001 tt0000002])
      expect(response.body).to include("1 added, 1 already hidden. 1 rows skipped")
    end

    it "refuses ratings files, which would hide everything the user watched" do
      create(:my_rating, tconst: "tt0000001")
      upload(RatingsCsv.export)
      expect(response.body).to include("looks like your ratings")
      upload("Const,Your Rating,Date Rated,Title\ntt0000001,8,2026-01-01,banana\n")
      expect(hidden).to be_empty
    end

    it "exports a file that can be imported back" do
      create(:blacklisted_title, tconst: "tt0000002")
      get blacklisted_titles_path(format: :csv)
      backup = response.body
      BlacklistedTitle.delete_all
      upload(backup)

      expect(hidden).to eq(["tt0000002"])
    end
  end
end
