# Handles the upload of a CSV file, redirecting to the given page with the outcome
module CsvImporting
  MAX_IMPORT_SIZE = 10.megabytes

  private

  # The block gets the file's content and returns the statistics, e.g. { added: 2, "already there": 1, invalid: 0 }
  def import_csv(page)
    file = params[:file]
    return redirect_to page, alert: "Choose a file first." unless file.respond_to?(:read)
    return redirect_to page, alert: "This file is too large to be such a list." if file.size > MAX_IMPORT_SIZE

    stats = yield file.read
    invalid = stats.delete(:invalid).to_i
    message = "#{stats.map { |label, count| "#{count} #{label}" }.join(', ')}."
    message += " #{invalid} rows skipped as invalid." if invalid.positive?
    redirect_to page, notice: message
  rescue CsvUpload::InvalidFile => e
    redirect_to page, alert: e.message
  end
end
