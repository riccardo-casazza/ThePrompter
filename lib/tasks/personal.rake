namespace :personal do
  desc "Show personal data statistics"
  task stats: :environment do
    puts "Personal Data Statistics:"
    puts ""
    puts "Favorite Persons:"
    puts "  Total: #{MyPreference.count}"
    puts "  Actors: #{MyPreference.actors.count}"
    puts "  Writers: #{MyPreference.writers.count}"
    puts "  Directors: #{MyPreference.directors.count}"
    puts ""
    puts "Blacklist:"
    puts "  Total: #{BlacklistedTitle.count}"
    puts ""
    puts "My Ratings:"
    puts "  Total: #{MyRating.count}"
    puts "  Highly rated (8+): #{MyRating.highly_rated.count}"
    puts "  Low rated (4-): #{MyRating.low_rated.count}"

    if MyRating.any?
      avg = MyRating.average(:rating).to_f.round(2)
      puts "  Average rating: #{avg}"
    end
  end
end
