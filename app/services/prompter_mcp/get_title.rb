module PrompterMcp
  class GetTitle < BaseTool
    tool_name "get_title"
    title "Get title details"
    description <<~TEXT
      Everything known about one movie or TV show: IMDb rating, the user's own rating, Plex libraries, awards,
      release dates and people. Only the user's favorite people have names; the others are listed as IMDb name IDs.
    TEXT
    input_schema(
      type: "object",
      additionalProperties: false,
      required: ["tconst"],
      properties: {
        tconst: { type: "string", description: "IMDb title ID (tt...) or IMDb URL. Use find_title to get it from a name." }
      }
    )

    class << self
      private

      def run(tconst:)
        id = tconst[/tt\d+/]
        raise InvalidRequest, "\"#{tconst}\" is not an IMDb title ID. Use find_title to search by name." unless id

        title = TitleBasic.find_by(tconst: id)
        raise InvalidRequest, "#{id} is not in the database. Episodes, specials and videos are not imported." unless title

        rating = TitleRating.find_by(tconst: id)
        plex_items = PlexLibraryItem.where(tconst: id).order(:library_name)
        {
          tconst: id,
          title: title.original_title,
          type: title.title_type,
          year: title.start_year,
          runtime_minutes: title.runtime_minutes,
          genres: title.genres&.split(","),
          imdb_url: title.imdb_url,
          imdb_rating: rating&.average_rating&.to_f,
          imdb_votes: rating&.num_votes,
          awards: TitleAward.find_by(tconst: id)&.award_labels.presence,
          **tmdb_details(id),
          favorite_people: favorite_people([id])[id],
          other_people: other_people(id),
          # Always present, as their absence is meaningful
          my_rating: MyRating.find_by(tconst: id)&.rating,
          blacklisted: BlacklistedTitle.exists?(tconst: id),
          in_plex: plex_items.any?,
          plex_libraries: plex_items.map { |item| { library: item.library_name, collections: item.collections.presence }.compact }
        }.reject { |key, value| value.nil? && key != :my_rating }
      end

      def tmdb_details(tconst)
        if (movie = TitleMovieTmdb.find_by(tconst: tconst))
          {
            french_theatrical_release: movie.theater_air_date_fr,
            italian_theatrical_release: movie.theater_air_date_it,
            home_release: movie.home_air_date
          }.merge(metadata(movie))
        elsif (show = TitleTvTmdb.find_by(tconst: tconst))
          {
            last_air_date: show.last_air_date,
            next_air_date: show.next_air_date,
            # Defaults to false in the database, so it means nothing until TMDB data was fetched
            continuing: (show.continuing if show.last_update && !show.tmdb_not_found)
          }.merge(metadata(show))
        else
          {}
        end
      end

      def metadata(record)
        {
          languages: record.languages.presence,
          original_language: record.original_language,
          production_countries: record.production_countries,
          production_region: record.production_region
        }
      end

      # { "director" => ["nm0000001"], ... }
      def other_people(tconst)
        TitlePrincipal
          .where(tconst: tconst)
          .where.not(nconst: MyPreference.select(:nconst))
          .order(:ordering)
          .pluck(:category, :nconst)
          .group_by(&:first)
          .transform_values { |people| people.map(&:second).uniq }
          .presence
      end
    end
  end
end
