require "csv"

# Reads and writes hidden titles as CSV. Also reads the CSV export of an IMDb list of titles.
class BlacklistCsv
  ID = "Const".freeze

  class << self
    def export
      CSV.generate do |csv|
        csv << [ID, "Original Title", "Year"]
        BlacklistedTitle.left_joins(:title_basic).order(:tconst)
          .pluck(:tconst, "title_basics.original_title", "title_basics.start_year")
          .each { |row| csv << row }
      end
    end

    # Adds titles, never removes any
    def import(content)
      table = CsvUpload.read(content, columns: [ID], description: "a list of titles")
      reject_ratings(table.headers)

      ids = table.map { |row| row[ID].to_s.strip }
      valid = ids.grep(/\Att\d+\z/).uniq
      added = valid - BlacklistedTitle.where(tconst: valid).pluck(:tconst)
      BlacklistedTitle.transaction { added.each { |tconst| BlacklistedTitle.create!(tconst: tconst) } }

      { "added": added.size, "already hidden": valid.size - added.size, invalid: ids.size - ids.grep(/\Att\d+\z/).size }
    end

    private

    # A ratings file also has title IDs: loading it here by mistake would hide everything the user watched.
    # IMDb lists have a rating column too, but also a position.
    def reject_ratings(headers)
      return if headers.exclude?(RatingsCsv::RATING) || headers.include?("Position")

      raise CsvUpload::InvalidFile, "This looks like your ratings, not a list of titles to hide. Import it from My Ratings."
    end
  end
end
