require "rails_helper"
require "tmpdir"

RSpec.describe PersonalDataBackupJob do
  around do |example|
    Dir.mktmpdir { |dir| @dir = Pathname.new(dir); example.run }
  end

  before { allow(described_class).to receive(:directory).and_return(@dir) }

  let(:today) { Date.current.iso8601 }

  it "writes today's files and drops the oldest ones" do
    create(:my_rating, tconst: "tt0000001", rating: 7)
    create(:my_preference, nconst: "nm0000001", primary_name: "Jane Doe")
    create(:blacklisted_title, tconst: "tt0000009")
    (1..described_class::KEEP).each { |i| @dir.join("ratings-2020-01-#{i.to_s.rjust(3, '0')}.csv").write("old") }

    described_class.new.perform

    files = @dir.children.map { |file| file.basename.to_s }
    expect(files.grep(/ratings/).size).to eq(described_class::KEEP)
    expect(files).not_to include("ratings-2020-01-001.csv")
    expect(@dir.join("ratings-#{today}.csv").read).to include("tt0000001,7")
    expect(@dir.join("favourites-#{today}.csv").read).to include("nm0000001,Jane Doe,actor")
    expect(@dir.join("blacklist-#{today}.csv").read).to include("tt0000009")
    expect(Setting.job_last_status("personal_data_backup")).to eq("success")
  end

  it "reports an empty table, still saving the other one" do
    create(:my_rating)

    expect { described_class.new.perform }.to raise_error("No favourites to back up")
    expect(@dir.children.map { |file| file.basename.to_s }).to eq(["ratings-#{today}.csv"])
    expect(Setting.job_last_status("personal_data_backup")).to eq("failed")
  end
end
