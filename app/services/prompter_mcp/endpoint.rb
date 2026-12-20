module PrompterMcp
  # Rack endpoint serving the MCP server over Streamable HTTP (see config/routes.rb).
  #
  # Stateless: each request is self-contained, so it works across Puma workers and code reloads.
  class Endpoint
    TOOLS = [SearchTitles, FindTitle, GetTitle, GetTasteProfile, DataStatus].freeze

    INSTRUCTIONS = <<~TEXT.freeze
      Read-only access to the user's personal movie and TV database: IMDb titles and ratings, TMDB release
      dates, their Plex library, their own IMDb ratings and their favorite people.
      To recommend something, combine get_taste_profile with search_titles, which hides titles the user has
      already rated or blacklisted. A title counts as watched when the user rated it.
      Titles are stored under their original title only (e.g. "La vita è bella", not "Life Is Beautiful").
      There are no plots or keywords: rely on your own knowledge for those.
    TEXT

    def self.call(env)
      server = MCP::Server.new(
        name: "theprompter",
        version: "1.0.0",
        instructions: INSTRUCTIONS,
        tools: TOOLS,
        configuration: MCP::Configuration.new(exception_reporter: method(:log_exception))
      )
      transport = MCP::Server::Transports::StreamableHTTPTransport.new(
        server,
        stateless: true,
        enable_json_response: true,
        serve_subscriptions_listen: false,
        # Deliberately reachable under any host name, without authentication: the app runs on a trusted
        # local network and every tool is read-only. Revisit before exposing it to the internet.
        dns_rebinding_protection: false
      )
      transport.call(env)
    end

    def self.log_exception(exception, _context)
      Rails.logger.error "MCP error: #{exception.class}: #{exception.message}\n#{exception.backtrace&.first(10)&.join("\n")}"
    end
    private_class_method :log_exception
  end
end
