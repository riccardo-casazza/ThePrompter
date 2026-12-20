require "rails_helper"

RSpec.describe "Awards", type: :request do
  before do
    { "tt0000001" => 1990, "tt0000002" => 2005, "tt0000003" => 2020 }.each do |tconst, year|
      create(:title_basic, tconst: tconst, original_title: "Winner #{year}", start_year: year)
      TitleAward.create!(tconst: tconst, oscar_best_picture: true)
    end
  end

  def years(**params)
    get awards_path, params: params
    response.body.scan(/Winner (\d{4})/).flatten.map(&:to_i).sort
  end

  it "applies each year on its own or both together" do
    expect(years).to eq([1990, 2005, 2020])
    expect(years(start_year: 2005, end_year: "")).to eq([2005, 2020])
    expect(years(start_year: "", end_year: 2005)).to eq([1990, 2005])
    expect(years(start_year: 2000, end_year: 2010)).to eq([2005])
  end

  it "explains years in the wrong order" do
    expect(years(start_year: 2010, end_year: 2000)).to be_empty
    expect(response.body).to include("End year must be greater than or equal to start year")
  end
end
