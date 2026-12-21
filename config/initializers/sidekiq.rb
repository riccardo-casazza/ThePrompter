Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1") }

  config.on(:startup) do
    schedule_file = Rails.root.join("config", "sidekiq_cron.yml")
    if File.exist?(schedule_file)
      schedule = YAML.load_file(schedule_file)
      # The file is the whole schedule: drop jobs that were taken out of it
      Sidekiq::Cron::Job.all.each { |job| job.destroy unless schedule.key?(job.name) }
      Sidekiq::Cron::Job.load_from_hash schedule
    end
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1") }
end
