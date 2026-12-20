require "sidekiq/web"
require "sidekiq/cron/web"

Rails.application.routes.draw do
  mount Sidekiq::Web => "/sidekiq"

  root "home#index"

  resources :titles, only: [:index]
  get "awards", to: "titles#awards"

  # MCP server for AI assistants (read-only). The lambda lets the endpoint be reloaded in development.
  match "mcp", to: ->(env) { PrompterMcp::Endpoint.call(env) }, via: :all

  get "health", to: proc { [200, {}, ["OK"]] }
end
