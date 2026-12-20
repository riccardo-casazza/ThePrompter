class TitlesController < ApplicationController
  MAX_YEAR_RANGE = 10

  def index
    @title_types = available_title_types
    @title_type = params[:title_type].presence
    @sort_by = params[:sort_by].presence || "original_title"
    @sort_direction = params[:sort_direction].presence || "asc"

    parse_common_filters
    parse_show_filters(default_show_already_watched: "no", default_show_wip: "no", default_show_documentaries: "no")

    @titles = []
    @error = nil

    if filters_valid?
      @titles = fetch_titles
      @preferences_by_tconst = fetch_preferences_for_titles(@titles)
    elsif params[:start_year].present? || params[:title_type].present?
      @error = validation_error_message
    end
  end

  def awards
    @title_type = "movie"
    @sort_by = params[:sort_by].presence || "start_year"
    @sort_direction = params[:sort_direction].presence || "desc"

    parse_common_filters
    parse_show_filters(default_show_already_watched: "yes", default_show_wip: "yes", default_show_documentaries: "yes")

    @titles = []
    @awards_by_tconst = {}
    @error = nil

    if awards_filters_valid?
      @titles = fetch_award_titles
      @preferences_by_tconst = fetch_preferences_for_titles(@titles)
      @awards_by_tconst = fetch_awards_for_titles(@titles)
    elsif params[:start_year].present?
      @error = awards_validation_error_message
    end
  end

  private

  def parse_common_filters
    @start_year = params[:start_year].presence&.to_i
    @end_year = params[:end_year].presence&.to_i
    @min_rating = params[:min_rating].presence&.to_f
    @max_rating = params[:max_rating].presence&.to_f
    @min_votes = params[:min_votes].presence&.to_i
    @language = params[:language].presence&.strip&.downcase
    @require_language_data = params[:require_language_data] == "1"
    @production_regions = Array(params[:production_regions]).reject(&:blank?)
    @available_regions = ProductionRegionMapper.all_regions
  end

  def parse_show_filters(default_show_already_watched:, default_show_wip:, default_show_documentaries:)
    @show_in_french_theaters = params[:show_in_french_theaters].presence || "yes"
    @show_in_italian_theaters = params[:show_in_italian_theaters].presence || "yes"
    @show_at_home = params[:show_at_home].presence || "yes"
    @show_in_plex = params[:show_in_plex].presence || "yes"
    @show_already_watched = params[:show_already_watched].presence || default_show_already_watched
    @show_wip = params[:show_wip].presence || default_show_wip
    @show_with_preferences = params[:show_with_preferences].presence || "yes"
    @show_in_collection = params[:show_in_collection].presence || "yes"
    @show_documentaries = params[:show_documentaries].presence || default_show_documentaries
  end

  def available_title_types
    TitleBasic.distinct.pluck(:title_type).sort
  end

  def filters_valid?
    return false unless @title_type.present?

    if @start_year && @end_year
      return false unless @start_year <= @end_year
      unless @show_in_plex == "only"
        return false if (@end_year - @start_year) > MAX_YEAR_RANGE
      end
    end

    true
  end

  def validation_error_message
    return "Please select a title type" if @title_type.blank?
    if @start_year && @end_year
      return "End year must be greater than or equal to start year" if @end_year < @start_year
      return "Year range cannot exceed #{MAX_YEAR_RANGE} years" if @show_in_plex != "only" && (@end_year - @start_year) > MAX_YEAR_RANGE
    end
    nil
  end

  def awards_filters_valid?
    return true unless @start_year && @end_year
    @start_year <= @end_year
  end

  def awards_validation_error_message
    "End year must be greater than or equal to start year" if @start_year && @end_year && @end_year < @start_year
  end

  def fetch_titles
    title_search(title_type: @title_type).results
  end

  def fetch_award_titles
    title_search(title_type: "movie", awards: :any).results
  end

  def title_search(**options)
    TitleSearch.new(
      start_year: @start_year,
      end_year: @end_year,
      min_rating: @min_rating,
      max_rating: @max_rating,
      min_votes: @min_votes,
      language: @language,
      require_language_data: @require_language_data,
      production_regions: @production_regions,
      sort_by: @sort_by,
      sort_direction: @sort_direction,
      show_in_french_theaters: @show_in_french_theaters,
      show_in_italian_theaters: @show_in_italian_theaters,
      show_at_home: @show_at_home,
      show_in_plex: @show_in_plex,
      show_already_watched: @show_already_watched,
      show_wip: @show_wip,
      show_with_preferences: @show_with_preferences,
      show_in_collection: @show_in_collection,
      show_documentaries: @show_documentaries,
      **options
    )
  end

  def fetch_preferences_for_titles(titles)
    return {} if titles.empty?

    tconsts = titles.map(&:tconst)
    matches = TitlePrincipal
      .joins("INNER JOIN my_preferences ON title_principals.nconst = my_preferences.nconst")
      .where(tconst: tconsts)
      .select("DISTINCT title_principals.tconst, title_principals.nconst, my_preferences.primary_name, title_principals.category, title_principals.ordering")
      .order("title_principals.ordering")

    abbreviations = { "director" => "D", "actor" => "A", "actress" => "A", "writer" => "W", "composer" => "C" }

    matches.group_by(&:tconst).transform_values do |people|
      people.group_by(&:nconst).map do |_nconst, person_roles|
        name = person_roles.first.primary_name
        roles = person_roles.map { |p| abbreviations[p.category] || p.category[0].upcase }.uniq.join(", ")
        "#{name} (#{roles})"
      end.join(", ")
    end
  end

  def fetch_awards_for_titles(titles)
    return {} if titles.empty?

    TitleAward.where(tconst: titles.map(&:tconst)).to_h do |award|
      [award.tconst, award.award_labels.join(", ")]
    end
  end
end
