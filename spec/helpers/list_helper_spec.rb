require "rails_helper"

RSpec.describe ListHelper, type: :helper do
  def text(html)
    html && Nokogiri::HTML.fragment(html).text.tr("\u00A0", " ").strip
  end

  it "shows IMDb ratings with short vote counts" do
    title = Struct.new(:average_rating, :num_votes)
    expect(text(helper.imdb_score(title.new(8.1, 1_118_285)))).to eq("8.1 1.12M")
    expect(text(helper.imdb_score(title.new(6.6, 234_491)))).to eq("6.6 234K")
    expect(text(helper.imdb_score(title.new(5.0, 88)))).to eq("5.0 88")
    expect(helper.imdb_score(title.new(nil, nil))).to be_nil
  end

  it "shows genres and runtime, whichever is known" do
    expect(text(helper.title_facts(build(:title_basic, genres: "Comedy,Drama", runtime_minutes: 116)))).to eq("Comedy, Drama · 1h 56m")
    expect(text(helper.title_facts(build(:title_basic, genres: nil, runtime_minutes: 45)))).to eq("45m")
    expect(helper.title_facts(build(:title_basic, genres: nil, runtime_minutes: nil))).to be_nil
  end
end
