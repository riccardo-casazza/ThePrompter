module PrompterMcp
  class SearchTitles < BaseTool
    MAX_LIMIT = 100
    DEFAULT_LIMIT = 25
    INCLUSION = { "include" => "yes", "exclude" => "no", "only" => "only" }.freeze

    # Boolean arguments: true keeps only matching titles, false excludes them, omitted does not filter
    BOOLEAN_FILTERS = {
      in_plex: :show_in_plex,
      in_plex_collection: :show_in_collection,
      has_favorite_people: :show_with_preferences,
      has_french_theatrical_release: :show_in_french_theaters,
      has_italian_theatrical_release: :show_in_italian_theaters,
      has_home_release: :show_at_home
    }.freeze

    tool_name "search_titles"
    title "Search titles"
    description <<~TEXT
      Search movies or TV shows by rating, year, genre, runtime, language, region, awards, person, release and
      Plex status. By default returns released movies the user has not rated yet, best rated first, without
      documentaries. Blacklisted titles never appear. Set min_votes (e.g. 5000) when sorting by rating, or
      obscure titles with a handful of votes come first. To look up a title by name use find_title.
    TEXT
    input_schema(
      type: "object",
      additionalProperties: false,
      properties: {
        title_type: { type: "string", enum: %w[movie tvMovie tvSeries tvMiniSeries short tvShort], description: "Default: movie" },
        start_year: { type: "integer", description: "First release year, inclusive" },
        end_year: { type: "integer", description: "Last release year, inclusive" },
        min_rating: { type: "number", description: "Minimum IMDb rating, inclusive (0-10)" },
        max_rating: { type: "number", description: "Maximum IMDb rating, exclusive (0-10)" },
        min_votes: { type: "integer", description: "Minimum number of IMDb votes" },
        min_runtime: { type: "integer", description: "Minutes, inclusive" },
        max_runtime: { type: "integer", description: "Minutes, inclusive" },
        genres: { type: "array", items: { type: "string" }, description: "IMDb genres the title must all have, e.g. Comedy, Sci-Fi, Film-Noir" },
        exclude_genres: { type: "array", items: { type: "string" }, description: "IMDb genres the title must not have" },
        language: { type: "string", description: "Spoken language, ISO 639-1 code, e.g. it" },
        production_regions: { type: "array", items: { type: "string", enum: ProductionRegionMapper.all_regions }, description: "Any of these" },
        awards: {
          type: "array", items: { type: "string", enum: ["any", *TitleAward::AWARD_COLUMNS.map(&:to_s)] },
          description: "Won at least one of these (movies only); \"any\" for any tracked award"
        },
        person: { type: "string", description: "Name of one of the user's favorite people, or any IMDb name ID (nm...)" },
        watched: { type: "string", enum: INCLUSION.keys, description: "Titles the user rated. Default: exclude" },
        unreleased: { type: "string", enum: INCLUSION.keys, description: "Titles not released yet. Default: exclude" },
        documentaries: { type: "string", enum: INCLUSION.keys, description: "Default: exclude, unless genres asks for Documentary" },
        in_plex: { type: "boolean", description: "true: only titles in the Plex library; false: only titles not in it" },
        in_plex_collection: { type: "boolean", description: "Whether it belongs to a Plex collection" },
        has_favorite_people: { type: "boolean", description: "Whether a favorite actor, director, writer or composer worked on it" },
        has_french_theatrical_release: { type: "boolean", description: "Has a French theatrical date, past or future (movies only)" },
        has_italian_theatrical_release: { type: "boolean", description: "Has an Italian theatrical date, past or future (movies only)" },
        has_home_release: { type: "boolean", description: "Has a home release date, past or future (movies only)" },
        sort_by: { type: "string", enum: TitleSearch::SORT_COLUMNS, description: "Default: average_rating" },
        sort_direction: { type: "string", enum: TitleSearch::SORT_DIRECTIONS, description: "Default: desc" },
        limit: { type: "integer", minimum: 1, maximum: MAX_LIMIT, description: "Default: #{DEFAULT_LIMIT}" }
      }
    )

    class << self
      private

      def run(title_type: "movie", person: nil, awards: [], genres: [], language: nil, watched: "exclude",
              unreleased: "exclude", documentaries: nil, sort_by: "average_rating", sort_direction: "desc",
              limit: DEFAULT_LIMIT, **filters)
        genres = genres.map { |genre| normalize_genre(genre) }
        documentaries ||= genres.include?("Documentary") ? "include" : "exclude"

        shows = filters.slice(*BOOLEAN_FILTERS.keys).to_h { |key, value| [BOOLEAN_FILTERS[key], value ? "only" : "no"] }
        options = filters.except(*BOOLEAN_FILTERS.keys)
        options[:exclude_genres] = options[:exclude_genres].map { |genre| normalize_genre(genre) } if options[:exclude_genres]

        titles = TitleSearch.new(
          title_type: title_type,
          awards: awards.include?("any") ? :any : awards,
          genres: genres,
          language: language&.strip&.downcase,
          person_nconsts: person && resolve_person(person),
          show_already_watched: INCLUSION.fetch(watched),
          show_wip: INCLUSION.fetch(unreleased),
          show_documentaries: INCLUSION.fetch(documentaries),
          sort_by: sort_by,
          sort_direction: sort_direction,
          nulls_last: true,
          limit: limit + 1, # one more to know whether results were cut
          **shows,
          **options
        ).results.to_a

        shown = titles.first(limit)
        favorites = favorite_people(shown.map(&:tconst))
        {
          count: shown.size,
          more_available: titles.size > limit,
          titles: shown.map { |title| title_summary(title, favorites: favorites[title.tconst]) }
        }
      end

      # "sci-fi" => "Sci-Fi"
      def normalize_genre(genre)
        genre.strip.split("-").map(&:capitalize).join("-")
      end

      def resolve_person(person)
        person = person.strip
        return [person] if person.match?(/\Anm\d+\z/)

        pattern = "%#{MyPreference.sanitize_sql_like(person)}%"
        nconsts = MyPreference.where("primary_name ILIKE ?", pattern).distinct.pluck(:nconst)
        return nconsts if person.present? && nconsts.any?

        raise InvalidRequest, "\"#{person}\" is not among the user's favorite people, and other names are not stored. " \
                              "Pass their IMDb name ID (nm...) if you know it."
      end
    end
  end
end
