class BlacklistedTitlesController < ApplicationController
  include CsvImporting

  SORTS = {
    "title" => "LOWER(COALESCE(title_basics.original_title, blacklist.tconst))",
    "type" => "title_basics.title_type",
    "year" => "title_basics.start_year",
    "imdb_rating" => "title_ratings.average_rating"
  }.freeze

  def index
    respond_to do |format|
      format.html do
        @query = params[:q].to_s.strip
        if @query.length >= 2
          @results = TitleLookup.call(@query, limit: 25).to_a
          @hidden = BlacklistedTitle.where(tconst: @results.map(&:tconst)).pluck(:tconst).to_set
        end
        load_titles
      end
      format.csv { send_data BlacklistCsv.export, filename: "blacklist-#{Date.current.iso8601}.csv", type: "text/csv" }
    end
  end

  # Hides a title; nothing happens if it already is
  def update
    return head :not_found unless TitleBasic.exists?(tconst: params[:tconst])

    BlacklistedTitle.find_or_create_by!(tconst: params[:tconst])
    head :no_content
  end

  def destroy
    BlacklistedTitle.where(tconst: params[:tconst]).delete_all
    head :no_content
  end

  def import
    import_csv(blacklisted_titles_path) { |content| BlacklistCsv.import(content) }
  end

  private

  # Sorted by title unless asked otherwise
  def load_titles
    @total = BlacklistedTitle.count
    @type = params[:type].presence
    @name = params[:name].to_s.strip
    direction = params[:sort_direction] == "desc" ? "DESC" : "ASC"

    scope = BlacklistedTitle
      .left_joins(:title_basic)
      .joins("LEFT JOIN title_ratings ON title_ratings.tconst = blacklist.tconst")
    @types = scope.where.not(title_basics: { title_type: nil }).distinct.pluck("title_basics.title_type").sort
    scope = scope.where(title_basics: { title_type: @type }) if @type
    if @name.present?
      scope = scope.where("title_basics.original_title ILIKE ?", "%#{BlacklistedTitle.sanitize_sql_like(@name)}%")
    end
    @titles = scope
      .select("blacklist.*, title_basics.original_title, title_basics.title_type, title_basics.start_year, " \
              "title_ratings.average_rating, title_ratings.num_votes")
      .order(Arel.sql("#{SORTS.fetch(params[:sort], SORTS['title'])} #{direction} NULLS LAST"), "blacklist.tconst")
      .to_a
  end
end
