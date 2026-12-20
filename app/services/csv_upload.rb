require "csv"

# Reads an uploaded CSV file, checking that it has the expected columns
class CsvUpload
  class InvalidFile < StandardError; end

  def self.read(content, columns:, description:)
    text = content.dup.force_encoding(Encoding::UTF_8).scrub.delete_prefix("\uFEFF")
    table = CSV.parse(text, headers: true)
    missing = columns - table.headers.compact
    return table if missing.empty?

    raise InvalidFile, "This is not #{description}: missing #{missing.map { |column| "\"#{column}\"" }.to_sentence}."
  rescue CSV::MalformedCSVError
    raise InvalidFile, "This file is not a valid CSV file."
  end

  def self.date(value)
    Date.iso8601(value.to_s.strip).in_time_zone
  rescue Date::Error
    nil
  end
end
