module PrompterMcp
  class FindTitle < BaseTool
    MAX_LIMIT = 25

    tool_name "find_title"
    title "Find a title by name"
    description <<~TEXT
      Find movies and TV shows by name and get their IMDb IDs, most popular first, exact matches on top. Includes
      titles the user already watched. Only original titles are stored, accents included: search "La vita è bella",
      not "Life Is Beautiful". If nothing is found, retry with the original-language title.
    TEXT
    input_schema(
      type: "object",
      additionalProperties: false,
      required: ["name"],
      properties: {
        name: { type: "string", minLength: 2, description: "All or part of the original title" },
        year: { type: "integer", description: "Release year, give or take one" },
        limit: { type: "integer", minimum: 1, maximum: MAX_LIMIT, description: "Default: 10" }
      }
    )

    class << self
      private

      def run(name:, year: nil, limit: 10)
        name = name.strip
        raise InvalidRequest, "name is too short" if name.length < 2

        titles = TitleLookup.call(name, year: year, limit: limit).to_a
        in_plex = PlexLibraryItem.where(tconst: titles.map(&:tconst)).distinct.pluck(:tconst).to_set

        {
          count: titles.size,
          titles: titles.map do |title|
            {
              tconst: title.tconst,
              title: title.original_title,
              type: title.title_type,
              year: title.start_year,
              imdb_rating: title.average_rating&.to_f,
              imdb_votes: title.num_votes,
              my_rating: title.my_rating,
              in_plex: in_plex.include?(title.tconst)
            }.compact
          end
        }
      end
    end
  end
end
