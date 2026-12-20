class FavoritesController < ApplicationController
  include CsvImporting

  SORTS = { "name" => "LOWER(primary_name)", "role" => "category" }.freeze

  def index
    respond_to do |format|
      format.html do
        @new_role = role_param(:new_role) || "actor"
        @query = params[:q].to_s.strip
        search_people if @query.length >= 2
        load_favorites
      end
      format.csv { send_data FavoritesCsv.export, filename: "favourites-#{Date.current.iso8601}.csv", type: "text/csv" }
    end
  end

  def create
    role = role_param(:role)
    return redirect_to favorites_path, alert: "Choose a role first." unless role

    person = PersonLookup.new.identify(params[:tmdb_id].to_i)
    return redirect_to favorites_path, alert: "TMDB doesn't know this person's IMDb ID, so they can't be added." unless person

    favorite = MyPreference.find_or_initialize_by(nconst: person[:nconst], category: role)
    if favorite.persisted?
      redirect_to favorites_path, notice: "#{favorite.primary_name} is already a favourite #{role}."
    else
      favorite.update!(primary_name: person[:name])
      redirect_to favorites_path, notice: "#{person[:name]} is now a favourite #{role}."
    end
  rescue PersonLookup::Unavailable => e
    redirect_to favorites_path, alert: e.message
  end

  def destroy
    # The table has no primary key: a person is identified by ID and role
    favorites = MyPreference.where(nconst: params[:nconst], category: params[:role])
    name = favorites.pick(:primary_name)
    favorites.delete_all

    redirect_to favorites_path, notice: name && "#{name} is no longer a favourite #{params[:role]}."
  end

  def import
    import_csv(favorites_path) { |content| FavoritesCsv.import(content, default_role: role_param(:role)) }
  end

  private

  def role_param(key)
    params[key] if MyPreference::CATEGORIES.include?(params[key])
  end

  def search_people
    @people = PersonLookup.new.search(@query)
  rescue PersonLookup::Unavailable => e
    @search_error = e.message
  end

  # Sorted by name unless asked otherwise
  def load_favorites
    @role = role_param(:role)
    @name = params[:name].to_s.strip
    direction = params[:sort_direction] == "desc" ? "DESC" : "ASC"

    scope = MyPreference.order(Arel.sql("#{SORTS.fetch(params[:sort], SORTS['name'])} #{direction}"), :primary_name, :nconst)
    scope = scope.where(category: @role) if @role
    scope = scope.where("primary_name ILIKE ?", "%#{MyPreference.sanitize_sql_like(@name)}%") if @name.present?
    @favorites = scope.to_a
    @total = MyPreference.count
  end
end
