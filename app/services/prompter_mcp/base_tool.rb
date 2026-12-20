module PrompterMcp
  # Base class for tools. Subclasses implement `.run(**arguments)` and return JSON-serializable data.
  class BaseTool < MCP::Tool
    STATEMENT_TIMEOUT = "20s".freeze

    class << self
      def inherited(subclass)
        super
        subclass.annotations(read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false)
      end

      def call(**arguments)
        arguments.delete(:server_context)
        respond(read_only { run(**arguments) })
      rescue InvalidRequest => e
        respond({ error: e.message }, error: true)
      rescue ActiveRecord::QueryCanceled
        respond({ error: "The query took longer than #{STATEMENT_TIMEOUT}. Narrow it down and try again." }, error: true)
      end

      private

      # PostgreSQL itself rejects any write made by a tool
      def read_only
        ApplicationRecord.transaction(requires_new: true) do
          ApplicationRecord.connection.execute("SET TRANSACTION READ ONLY")
          ApplicationRecord.connection.execute("SET LOCAL statement_timeout = '#{STATEMENT_TIMEOUT}'")
          yield
        end
      end

      def respond(data, error: false)
        MCP::Tool::Response.new([{ type: "text", text: data.to_json }], error: error)
      end

      # One search result, without empty fields
      def title_summary(title, favorites: nil)
        {
          tconst: title.tconst,
          title: title.original_title,
          year: title.start_year,
          runtime_minutes: title.runtime_minutes,
          genres: title.genres&.split(","),
          imdb_rating: title.average_rating&.to_f,
          imdb_votes: title.num_votes,
          my_rating: title.my_rating,
          in_plex: title.in_plex,
          plex_collections: title.plex_collections,
          french_theatrical_release: title.theater_air_date_fr,
          italian_theatrical_release: title.theater_air_date_it,
          home_release: title.home_air_date,
          languages: title.languages,
          production_region: title.production_region,
          favorite_people: favorites
        }.compact_blank.merge(in_plex: title.in_plex)
      end

      # { tconst => ["Name (director, writer)", ...] }, for the user's favorite people only
      def favorite_people(tconsts)
        rows = TitlePrincipal
          .joins("INNER JOIN my_preferences ON title_principals.nconst = my_preferences.nconst")
          .where(tconst: tconsts)
          .order(:ordering)
          .pluck(:tconst, "my_preferences.primary_name", "title_principals.category")

        rows.group_by(&:first).transform_values do |people|
          people.group_by(&:second).map { |name, roles| "#{name} (#{roles.map(&:third).uniq.join(', ')})" }
        end
      end
    end
  end
end
