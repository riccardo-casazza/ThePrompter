module PrompterMcp
  class GetTasteProfile < BaseTool
    FAVORITES_LIMIT = 25

    tool_name "get_taste_profile"
    title "Get the user's taste profile"
    description <<~TEXT
      Summary of what the user likes, from their IMDb ratings (1-10) and favorite people: rating distribution,
      averages by genre, decade and title type compared with IMDb users, best and worst rated titles, and the
      favorite people whose work they rate highest. "vs_imdb" is the user's average minus the IMDb average for
      the same titles: positive means they like it more than most.
    TEXT
    input_schema(
      type: "object",
      additionalProperties: false,
      properties: {
        min_titles: { type: "integer", minimum: 1, description: "Leave out genres, decades and people with fewer rated titles. Default: 3" }
      }
    )

    class << self
      private

      def run(min_titles: 3)
        {
          rated_titles: MyRating.count,
          average_rating: MyRating.average(:rating)&.to_f&.round(2),
          rating_distribution: MyRating.group(:rating).order(:rating).count,
          by_type: averages("title_basics.title_type", min_titles),
          by_genre: averages(
            "genre", min_titles,
            join: "CROSS JOIN LATERAL unnest(string_to_array(title_basics.genres, ',')) AS genre"
          ),
          by_decade: averages("(title_basics.start_year / 10) * 10", min_titles),
          highest_rated: rated_titles(:desc),
          lowest_rated: rated_titles(:asc),
          favorite_people_counts: MyPreference.group(:category).count,
          favorite_people_rated_highest: people_averages(min_titles)
        }
      end

      def ratings
        MyRating
          .joins("INNER JOIN title_basics ON title_basics.tconst = my_ratings.tconst")
          .joins("LEFT JOIN title_ratings ON title_ratings.tconst = my_ratings.tconst")
      end

      # Best rated groups first
      def averages(expression, min_titles, join: nil)
        rows = ratings
          .joins(join)
          .where("#{expression} IS NOT NULL")
          .group(Arel.sql(expression))
          .having("COUNT(*) >= ?", min_titles)
          .order(Arel.sql("AVG(my_ratings.rating) DESC, COUNT(*) DESC"))
          .pluck(Arel.sql(expression), Arel.sql("COUNT(*)"), Arel.sql("AVG(my_ratings.rating)"),
                 Arel.sql("AVG(my_ratings.rating - title_ratings.average_rating)"))

        rows.map do |name, count, average, difference|
          { name: name, titles: count, my_average: average.to_f.round(2), vs_imdb: difference&.to_f&.round(2) }.compact
        end
      end

      # Ties are broken by popularity, as those titles say more to the reader
      def rated_titles(direction)
        ratings
          .order(rating: direction)
          .order(Arel.sql("title_ratings.num_votes DESC NULLS LAST"))
          .limit(15)
          .pluck("title_basics.tconst", "title_basics.original_title", "title_basics.start_year", "my_ratings.rating")
          .map { |tconst, title, year, rating| { tconst: tconst, title: title, year: year, my_rating: rating }.compact }
      end

      def people_averages(min_titles)
        # One row per person and title, whatever the number of roles
        credits = TitlePrincipal
          .joins("INNER JOIN my_ratings ON my_ratings.tconst = title_principals.tconst")
          .where(nconst: MyPreference.select(:nconst))
          .distinct
          .select("title_principals.nconst, title_principals.tconst, my_ratings.rating")
        people = TitlePrincipal
          .from(credits, :credits)
          .group("credits.nconst")
          .having("COUNT(*) >= ?", min_titles)
          .order(Arel.sql("AVG(credits.rating) DESC, COUNT(*) DESC"))
          .limit(FAVORITES_LIMIT)
          .pluck(Arel.sql("credits.nconst"), Arel.sql("COUNT(*)"), Arel.sql("AVG(credits.rating)"))

        preferences = MyPreference.where(nconst: people.map(&:first)).group_by(&:nconst)
        people.map do |nconst, count, average|
          favorites = preferences[nconst]
          {
            name: favorites.first.primary_name, nconst: nconst, favorite_as: favorites.map(&:category).sort,
            titles: count, my_average: average.to_f.round(2)
          }
        end
      end
    end
  end
end
