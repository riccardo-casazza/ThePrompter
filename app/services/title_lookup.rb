# Finds titles by (part of) their original name, or by IMDb ID or URL.
# Exact matches come first, then the most popular.
class TitleLookup
  def self.call(query, year: nil, limit: 10)
    scope = TitleBasic
      .joins("LEFT JOIN title_ratings ON title_ratings.tconst = title_basics.tconst")
      .joins("LEFT JOIN my_ratings ON my_ratings.tconst = title_basics.tconst")
      .select("title_basics.*, title_ratings.average_rating, title_ratings.num_votes, my_ratings.rating AS my_rating")
      .limit(limit)

    id = query[/\btt\d{7,}\b/]
    return scope.where(tconst: id) if id

    scope = scope.where(start_year: (year - 1)..(year + 1)) if year
    exact_first = TitleBasic.sanitize_sql_array(["(LOWER(title_basics.original_title) = LOWER(?)) DESC", query])
    scope
      .where("title_basics.original_title ILIKE ?", "%#{TitleBasic.sanitize_sql_like(query)}%")
      .order(Arel.sql(exact_first), Arel.sql("title_ratings.num_votes DESC NULLS LAST"), :tconst)
  end
end
