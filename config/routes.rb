require "sidekiq/web"
require "sidekiq/cron/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq"

  root "home#index"

  resources :titles, only: [:index]
  get "awards", to: "titles#awards"

  resources :ratings, only: [:index, :update, :destroy], param: :tconst, constraints: { tconst: /tt\d+/ } do
    post :import, on: :collection
  end

  resources :favorites, only: [:index, :create, :destroy], param: :nconst, constraints: { nconst: /nm\d+/ } do
    post :import, on: :collection
  end

  resources :blacklisted_titles, path: "blacklist", only: [:index, :update, :destroy], param: :tconst,
                                 constraints: { tconst: /tt\d+/ } do
    post :import, on: :collection
  end

  # MCP server for AI assistants (read-only). The lambda lets the endpoint be reloaded in development.
  match "mcp", to: ->(env) { PrompterMcp::Endpoint.call(env) }, via: :all

  get "health", to: proc { [200, {}, ["OK"]] }
end
