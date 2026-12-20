require "rails_helper"

RSpec.describe "Home", type: :request do
  it "shows the collection and the links" do
    create(:my_rating)
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("<b>1</b><span>titles rated</span>", "Plex delete candidates")
  end
end
