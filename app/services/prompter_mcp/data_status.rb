module PrompterMcp
  class DataStatus < BaseTool
    # Small tables: exact count and latest import
    PERSONAL_DATA = {
      my_ratings: MyRating, favorite_people: MyPreference, blacklist: BlacklistedTitle,
      plex_library: PlexLibraryItem, awards: TitleAward
    }.freeze
    # Large tables: counting them exactly takes too long
    LARGE_TABLES = %w[title_basics title_principals title_ratings].freeze

    tool_name "data_status"
    title "Check data freshness"
    description <<~TEXT
      How complete and recent the data is: last job runs, imports in progress, row counts and last update dates.
      Use it when results look outdated or unexpectedly empty.
    TEXT
    input_schema(type: "object", additionalProperties: false, properties: {})

    class << self
      private

      def run
        {
          now: Time.current,
          jobs: Setting.all_job_statuses,
          imports_in_progress: Setting.imports_in_progress,
          personal_data: PERSONAL_DATA.transform_values { |model| { rows: model.count, last_update: model.maximum(:updated_at) } },
          imdb_approximate_rows: approximate_rows,
          tmdb: { movies: tmdb_status(TitleMovieTmdb), tv_shows: tmdb_status(TitleTvTmdb) }
        }
      end

      # PostgreSQL's own estimate; nil when the table was never analyzed
      def approximate_rows
        LARGE_TABLES.index_with do |table|
          estimate = ApplicationRecord.connection.select_value(
            "SELECT reltuples::bigint FROM pg_class WHERE oid = to_regclass('#{table}')"
          )
          estimate if estimate && estimate >= 0
        end
      end

      def tmdb_status(model)
        total, fetched, not_found, last_update = model.pick(
          Arel.sql("COUNT(*)"), Arel.sql("COUNT(last_update)"),
          Arel.sql("COUNT(*) FILTER (WHERE tmdb_not_found)"), Arel.sql("MAX(last_update)")
        )
        { rows: total, fetched_from_tmdb: fetched, not_found_on_tmdb: not_found, last_update: last_update }
      end
    end
  end
end
