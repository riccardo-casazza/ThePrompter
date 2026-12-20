require "csv"

# Reads and writes favourite people as CSV. Also reads the CSV export of an IMDb list of people,
# which has the same ID and name columns but no role.
class FavoritesCsv
  ID = "Const".freeze
  NAME = "Name".freeze
  ROLE = "Role".freeze

  class << self
    def export
      CSV.generate do |csv|
        csv << [ID, NAME, ROLE]
        MyPreference.order(:category, :primary_name, :nconst).pluck(:nconst, :primary_name, :category)
          .each { |row| csv << row }
      end
    end

    # Adds people, never changes or removes any. default_role applies to rows without a role.
    def import(content, default_role:)
      table = CsvUpload.read(content, columns: [ID, NAME], description: "a list of people")
      people, invalid = {}, 0
      table.each do |row|
        nconst, name = row[ID].to_s.strip, row[NAME].to_s.strip
        role = row[ROLE].to_s.strip.downcase.presence || default_role
        if nconst.match?(/\Anm\d+\z/) && name.present? && MyPreference::CATEGORIES.include?(role)
          people[[nconst, role]] = name
        else
          invalid += 1
        end
      end

      existing = MyPreference.pluck(:nconst, :category).to_set
      added = people.reject { |key, _| existing.include?(key) }
      MyPreference.transaction do
        added.each { |(nconst, role), name| MyPreference.create!(nconst: nconst, category: role, primary_name: name) }
      end

      { added: added.size, "already favourites": people.size - added.size, invalid: invalid }
    end
  end
end
