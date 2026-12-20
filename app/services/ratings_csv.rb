require "csv"

# Reads and writes personal ratings as CSV, using the column names of IMDb's ratings export.
class RatingsCsv
  ID = "Const".freeze
  RATING = "Your Rating".freeze
  DATE = "Date Rated".freeze

  class << self
    def export
      CSV.generate do |csv|
        csv << [ID, RATING, DATE, "Original Title", "Year"]
        MyRating.left_joins(:title_basic).order(:tconst)
          .pluck(:tconst, :rating, :updated_at, "title_basics.original_title", "title_basics.start_year")
          .each { |tconst, rating, updated_at, *title| csv << [tconst, rating, updated_at.to_date, *title] }
      end
    end

    # Adds and updates ratings, never removes any. When a title is already rated, the most recent rating wins:
    # updated_at holds the date of the rating, including for imported ones.
    def import(content)
      rows, invalid = parse(content)
      current = MyRating.where(tconst: rows.keys).index_by(&:tconst)
      added, updated = 0, 0

      MyRating.transaction do
        rows.each do |tconst, attributes|
          record = current[tconst]
          if record.nil?
            MyRating.create!(tconst: tconst, **attributes)
            added += 1
          elsif record.rating != attributes[:rating] && newer?(attributes, record)
            record.update!(attributes)
            updated += 1
          end
        end
      end

      { added: added, changed: updated, "already up to date": rows.size - added - updated, invalid: invalid }
    end

    private

    def parse(content)
      table = CsvUpload.read(content, columns: [ID, RATING], description: "an IMDb ratings export")
      rows, invalid = {}, 0
      table.each do |row|
        tconst = row[ID].to_s.strip
        rating = Integer(row[RATING].to_s.strip, 10, exception: false)
        if tconst.match?(/\Att\d+\z/) && rating&.between?(1, 10)
          rows[tconst] = { rating: rating, updated_at: CsvUpload.date(row[DATE]) }.compact
        else
          invalid += 1
        end
      end
      [rows, invalid]
    end

    def newer?(attributes, record)
      attributes[:updated_at].present? && attributes[:updated_at].to_date > record.updated_at.to_date
    end
  end
end
