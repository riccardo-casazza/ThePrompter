# Saves personal ratings, favourite people and hidden titles to dated CSV files, as the app holds the only copy.
class PersonalDataBackupJob
  include Sidekiq::Job
  sidekiq_options queue: :default

  JOB_NAME = "personal_data_backup".freeze
  KEEP = 60

  def self.directory
    Pathname.new(ENV["BACKUP_DIR"].presence || Rails.root.join("storage/backups"))
  end

  def perform
    Setting.job_started!(JOB_NAME)
    self.class.directory.mkpath

    # An emptied table must never push good backups out
    empty = []
    MyRating.none? ? empty << "ratings" : save("ratings", RatingsCsv.export)
    MyPreference.none? ? empty << "favourites" : save("favourites", FavoritesCsv.export)
    save("blacklist", BlacklistCsv.export) if BlacklistedTitle.any? # hiding nothing is fine
    raise "No #{empty.join(' and ')} to back up" if empty.any?

    Setting.job_completed!(JOB_NAME)
  rescue StandardError => e
    Setting.job_failed!(JOB_NAME, e.message)
    raise
  end

  private

  def save(name, content)
    directory = self.class.directory
    partial = directory.join("#{name}.tmp")
    partial.write(content)
    partial.rename(directory.join("#{name}-#{Date.current.iso8601}.csv"))

    directory.glob("#{name}-*.csv").sort.reverse.drop(KEEP).each(&:delete)
  end
end
