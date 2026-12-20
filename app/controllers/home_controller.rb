class HomeController < ApplicationController
  def index
    @counts = { ratings: MyRating.count, favorites: MyPreference.count, hidden: BlacklistedTitle.count,
                plex: PlexLibraryItem.movies.distinct.count(:tconst) }
  end
end
