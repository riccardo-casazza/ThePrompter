class RatingsController < ApplicationController
  include CsvImporting

  PER_PAGE = 100

  RATING_SORTS = {
    "title" => "LOWER(COALESCE(title_basics.original_title, my_ratings.tconst))",
    "year" => "title_basics.start_year",
    "my_rating" => "my_ratings.rating"
  }.freeze
  RESULT_SORTS = {
    "title" => "LOWER(title_basics.original_title)",
    "type" => "title_basics.title_type",
    "year" => "title_basics.start_year",
    "imdb_rating" => "title_basics.average_rating",
    "my_rating" => "title_basics.my_rating"
  }.freeze

  def index
    respond_to do |format|
      format.html do
        @query = params[:q].to_s.strip
        @results = search_results if @query.length >= 2
        @total = MyRating.count
        @pages = [(@total / PER_PAGE.to_f).ceil, 1].max
        @page = params[:page].to_i.clamp(1, @pages)
        @offset = (@page - 1) * PER_PAGE
        @ratings = sorted_ratings.offset(@offset).limit(PER_PAGE).to_a
      end
      format.csv { send_data RatingsCsv.export, filename: "ratings-#{Date.current.iso8601}.csv", type: "text/csv" }
    end
  end

  def update
    return head :not_found unless TitleBasic.exists?(tconst: params[:tconst]) || MyRating.exists?(tconst: params[:tconst])
    return head :unprocessable_entity unless params[:rating].to_s.match?(/\A([1-9]|10)\z/)

    MyRating.rate!(params[:tconst], params[:rating])
    head :no_content
  end

  def destroy
    MyRating.rate!(params[:tconst], nil)
    head :no_content
  end

  def import
    import_csv(ratings_path) { |content| RatingsCsv.import(content) }
  end

  private

  # Most recent first, unless sorted by a column
  def sorted_ratings
    MyRating
      .left_joins(:title_basic)
      .preload(:title_basic)
      .order(*sort_clause(RATING_SORTS, :sort), updated_at: :desc, tconst: :asc)
  end

  # Best matches first, unless sorted by a column. Sorting applies to the matches shown.
  def search_results
    matches = TitleLookup.call(@query, limit: 25)
    order = sort_clause(RESULT_SORTS, :results_sort)
    return matches.to_a if order.empty?

    TitleBasic.from(matches, :title_basics).order(*order, :tconst).to_a
  end

  def sort_clause(columns, param)
    expression = columns[params[param]]
    return [] unless expression

    [Arel.sql("#{expression} #{params["#{param}_direction"] == 'desc' ? 'DESC' : 'ASC'} NULLS LAST")]
  end
end
