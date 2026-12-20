# Finds people on TMDB, which knows their IMDb name IDs
class PersonLookup
  class Unavailable < StandardError; end

  MAX_RESULTS = 10
  NETWORK_ERRORS = [Tmdb::Client::ApiError, HTTParty::Error, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError].freeze

  Person = Struct.new(:tmdb_id, :name, :department, :known_for, keyword_init: true)

  def initialize(client: Tmdb::Client.new)
    @client = client
  end

  # By name, or by IMDb ID or URL
  def search(query)
    nconst = query[/\bnm\d{7,}\b/]
    people = request { nconst ? @client.find_by_imdb_id(nconst)["person_results"] : @client.search_people(query)["results"] }

    Array(people).first(MAX_RESULTS).map do |person|
      titles = Array(person["known_for"]).filter_map { |title| title["title"] || title["name"] }
      Person.new(tmdb_id: person["id"], name: person["name"], department: person["known_for_department"], known_for: titles)
    end
  end

  # { nconst:, name: }, or nil when TMDB has no IMDb ID for this person
  def identify(tmdb_id)
    details = request { @client.person_details(tmdb_id) }
    return unless details["imdb_id"].to_s.match?(/\Anm\d+\z/) && details["name"].present?

    { nconst: details["imdb_id"], name: details["name"].strip }
  rescue Tmdb::Client::NotFoundError
    nil
  end

  private

  def request
    yield
  rescue Tmdb::Client::NotFoundError
    raise
  rescue *NETWORK_ERRORS => e
    Rails.logger.error "TMDB person lookup failed: #{e.class}"
    raise Unavailable, "TMDB can't be reached right now. Please try again in a moment."
  end
end
