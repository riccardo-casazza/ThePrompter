# Builds the title search query shared by the web UI and the MCP server.
#
# The `show_*` options are tri-state: "yes" (no filtering), "no" (exclude) or "only".
# Blacklisted titles are always excluded.
class TitleSearch
  TV_TYPES = Tmdb::Consolidator::TV_TYPES

  SORT_COLUMNS = %w[
    original_title start_year average_rating num_votes my_rating
    theater_air_date_fr theater_air_date_it home_air_date in_plex
  ].freeze
  SORT_DIRECTIONS = %w[asc desc].freeze

  SHOW_FILTERS = %i[
    show_in_french_theaters show_in_italian_theaters show_at_home show_in_plex show_already_watched
    show_wip show_with_preferences show_in_collection show_documentaries
  ].freeze

  # A title can be in several Plex libraries; aggregate so that it still yields a single row
  PLEX_JOIN = <<~SQL.squish.freeze
    LEFT JOIN (
      SELECT tconst, string_agg(DISTINCT NULLIF(collections, ''), ', ') AS collections
      FROM plex_library_items GROUP BY tconst
    ) plex_library_items ON title_basics.tconst = plex_library_items.tconst
  SQL

  def initialize(title_type:, awards: nil, start_year: nil, end_year: nil, min_rating: nil, max_rating: nil,
                 min_votes: nil, min_runtime: nil, max_runtime: nil, genres: [], exclude_genres: [],
                 language: nil, require_language_data: false, production_regions: [], person_nconsts: nil,
                 sort_by: nil, sort_direction: nil, nulls_last: false, limit: 500, **show_filters)
    unknown = show_filters.keys - SHOW_FILTERS
    raise ArgumentError, "Unknown filters: #{unknown.join(', ')}" if unknown.any?

    @title_type = title_type
    @awards = awards
    @start_year = start_year
    @end_year = end_year
    @min_rating = min_rating
    @max_rating = max_rating
    @min_votes = min_votes
    @min_runtime = min_runtime
    @max_runtime = max_runtime
    @genres = genres
    @exclude_genres = exclude_genres
    @language = language
    @require_language_data = require_language_data
    @production_regions = production_regions
    @person_nconsts = person_nconsts
    @sort_by = SORT_COLUMNS.include?(sort_by) ? sort_by : "original_title"
    @sort_direction = SORT_DIRECTIONS.include?(sort_direction) ? sort_direction : "asc"
    @nulls_last = nulls_last
    @limit = limit
    @show = SHOW_FILTERS.index_with("yes").merge(show_filters)
  end

  def results
    scope = base_query.where(title_type: @title_type).where.not(tconst: BlacklistedTitle.select(:tconst))
    scope = apply_awards_filter(scope)
    scope = apply_basic_filters(scope)
    scope = apply_genre_filters(scope)
    scope = apply_people_filters(scope)
    scope = apply_availability_filters(scope)
    scope = apply_already_watched_filter(scope)
    scope = apply_wip_filter(scope)
    scope = apply_language_filter(scope)
    scope = scope.where("#{metadata_table}.production_region": @production_regions) if @production_regions.any?

    apply_sorting(scope.distinct).limit(@limit)
  end

  private

  def tv?
    TV_TYPES.include?(@title_type)
  end

  # Languages and regions live in a different table for movies and TV shows
  def metadata_table
    tv? ? "title_tv_tmdb" : "title_movie_tmdb"
  end

  def base_query
    scope = TitleBasic
      .select(
        "title_basics.tconst",
        "title_basics.original_title",
        "title_basics.start_year",
        "title_basics.runtime_minutes",
        "title_basics.genres",
        "title_ratings.average_rating",
        "title_ratings.num_votes",
        "title_movie_tmdb.theater_air_date_fr",
        "title_movie_tmdb.theater_air_date_it",
        "title_movie_tmdb.home_air_date",
        "#{metadata_table}.languages",
        "#{metadata_table}.production_region",
        "CASE WHEN plex_library_items.tconst IS NOT NULL THEN true ELSE false END AS in_plex",
        "plex_library_items.collections AS plex_collections",
        "my_ratings.rating AS my_rating"
      )
      .joins("LEFT JOIN title_ratings ON title_basics.tconst = title_ratings.tconst")
      .joins("LEFT JOIN title_movie_tmdb ON title_basics.tconst = title_movie_tmdb.tconst")
      .joins(PLEX_JOIN)
      .joins("LEFT JOIN my_ratings ON title_basics.tconst = my_ratings.tconst")
    scope = scope.joins("LEFT JOIN title_tv_tmdb ON title_basics.tconst = title_tv_tmdb.tconst") if tv?
    scope
  end

  # awards: nil (no filter), :any, or a list of TitleAward::AWARD_COLUMNS (won at least one)
  def apply_awards_filter(scope)
    return scope if @awards.blank?

    awards = TitleAward.all
    awards = @awards.map { |column| TitleAward.where(column => true) }.reduce(:or) unless @awards == :any
    scope.where(tconst: awards.select(:tconst))
  end

  def apply_basic_filters(scope)
    scope = scope.where("title_basics.start_year >= ?", @start_year) if @start_year
    scope = scope.where("title_basics.start_year <= ?", @end_year) if @end_year
    scope = scope.where("title_ratings.average_rating >= ?", @min_rating) if @min_rating
    scope = scope.where("title_ratings.average_rating < ?", @max_rating) if @max_rating
    scope = scope.where("title_ratings.num_votes >= ?", @min_votes) if @min_votes
    scope = scope.where("title_basics.runtime_minutes >= ?", @min_runtime) if @min_runtime
    scope = scope.where("title_basics.runtime_minutes <= ?", @max_runtime) if @max_runtime
    scope
  end

  def apply_genre_filters(scope)
    @genres.each do |genre|
      scope = scope.where("? = ANY(string_to_array(title_basics.genres, ','))", genre)
    end
    @exclude_genres.each do |genre|
      scope = scope.where("title_basics.genres IS NULL OR ? <> ALL(string_to_array(title_basics.genres, ','))", genre)
    end

    tri_state(scope, :show_documentaries,
              only: "title_basics.genres LIKE '%Documentary%'",
              no: "title_basics.genres NOT LIKE '%Documentary%' OR title_basics.genres IS NULL")
  end

  def apply_people_filters(scope)
    unless @person_nconsts.nil?
      scope = scope.where(tconst: TitlePrincipal.where(nconst: @person_nconsts).select(:tconst))
    end

    has_preferences = "EXISTS (SELECT 1 FROM title_principals INNER JOIN my_preferences " \
                      "ON title_principals.nconst = my_preferences.nconst " \
                      "WHERE title_principals.tconst = title_basics.tconst)"
    tri_state(scope, :show_with_preferences, only: has_preferences, no: "NOT #{has_preferences}")
  end

  def apply_availability_filters(scope)
    {
      show_in_french_theaters: "title_movie_tmdb.theater_air_date_fr",
      show_in_italian_theaters: "title_movie_tmdb.theater_air_date_it",
      show_at_home: "title_movie_tmdb.home_air_date",
      show_in_plex: "plex_library_items.tconst",
      show_in_collection: "plex_library_items.collections"
    }.reduce(scope) do |filtered, (filter, column)|
      tri_state(filtered, filter, only: "#{column} IS NOT NULL", no: "#{column} IS NULL")
    end
  end

  def apply_already_watched_filter(scope)
    tri_state(scope, :show_already_watched, only: "my_ratings.tconst IS NOT NULL", no: "my_ratings.tconst IS NULL")
  end

  # WIP = not released yet
  def apply_wip_filter(scope)
    return scope if @show[:show_wip] == "yes"

    released_condition = "(title_ratings.num_votes > 0 AND (" \
      "(title_movie_tmdb.home_air_date <= :today OR title_movie_tmdb.theater_air_date_fr <= :today OR title_movie_tmdb.theater_air_date_it <= :today) OR " \
      "(title_movie_tmdb.home_air_date IS NULL AND title_movie_tmdb.theater_air_date_fr IS NULL AND title_movie_tmdb.theater_air_date_it IS NULL AND title_basics.start_year < :current_year)" \
      "#{' OR title_tv_tmdb.last_air_date <= :today' if tv?}))"
    filter_params = { today: Date.current, current_year: Date.current.year }

    if @show[:show_wip] == "only"
      # IS NOT TRUE also keeps titles without ratings, for which the condition is NULL
      scope.where("#{released_condition} IS NOT TRUE", filter_params)
    else
      scope.where(released_condition, filter_params)
    end
  end

  def apply_language_filter(scope)
    column = "#{metadata_table}.languages"
    scope = scope.where("#{column} IS NOT NULL AND #{column} != ''") if @require_language_data
    return scope if @language.blank?

    scope.where("? = ANY(string_to_array(#{column}, ', '))", @language)
  end

  def apply_sorting(scope)
    return scope.order(@sort_by => @sort_direction) unless @nulls_last

    scope.order(Arel.sql("#{@sort_by} #{@sort_direction} NULLS LAST"), :tconst)
  end

  def tri_state(scope, filter, only:, no:)
    case @show[filter]
    when "only" then scope.where(only)
    when "yes" then scope
    else scope.where(no)
    end
  end
end
