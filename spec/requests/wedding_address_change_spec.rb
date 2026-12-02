require "rails_helper"

RSpec.describe "Wedding address change", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let(:wedding) { create(:wedding, address: "Old Fort, Jaipur", place_id: "old", starts_on: Date.new(2027, 2, 12)) }
  let!(:mehendi) { create(:event, wedding: wedding, name: "Mehendi", address: "Old Fort, Jaipur", venue_name: "Lawn") }
  let!(:sangeet) { create(:event, wedding: wedding, name: "Sangeet", address: "Old Fort, Jaipur", venue_name: "Hall", starts_at: Time.utc(2027, 2, 11, 13)) }
  let(:new_address) { { address: "New Palace, Jaipur", place_id: "new" } }

  before do
    stub_const("VenueChangeNoticeJob", Class.new(ApplicationJob) { def perform(*) = nil })
    create(:membership, user: user, wedding: wedding, role: "organizer")
    sign_in(user)
    travel_to Time.zone.local(2026, 12, 2)
  end

  after { travel_back }

  it "asks before saving when events share the old address" do
    patch wedding_path(wedding), params: { wedding: new_address.merge(title: wedding.title, whatsapp_template: "Hi {link}") }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Mehendi", "Sangeet", "New Palace, Jaipur", "Update the events too", "Only the wedding")
    expect(response.body).to include('name="wedding[whatsapp_template]"')
    expect(wedding.reload.address).to eq("Old Fort, Jaipur")
  end

  it "updates the events on yes and names them in the flash" do
    patch wedding_path(wedding), params: { wedding: new_address, apply_to_events: "yes" }
    expect(response).to redirect_to(wedding_events_path(wedding))
    expect(flash[:notice]).to eq("Updated the address on Mehendi and Sangeet. Their venue names are now empty; please add them.")
    expect(wedding.reload.address).to eq("New Palace, Jaipur")
    expect(mehendi.reload).to have_attributes(address: "New Palace, Jaipur", place_id: "new", venue_name: nil)
  end

  it "saves only the wedding on no" do
    expect {
      patch wedding_path(wedding), params: { wedding: new_address, apply_to_events: "no" }
    }.not_to have_enqueued_job(VenueChangeNoticeJob)
    expect(response).to redirect_to(wedding_path(wedding))
    expect(wedding.reload.address).to eq("New Palace, Jaipur")
    expect(mehendi.reload).to have_attributes(address: "Old Fort, Jaipur", venue_name: "Lawn")
  end

  it "saves directly when no events match" do
    Event.update_all(address: "Elsewhere")
    patch wedding_path(wedding), params: { wedding: new_address }
    expect(response).to redirect_to(wedding_path(wedding))
    expect(wedding.reload.address).to eq("New Palace, Jaipur")
  end

  it "re-renders the form for an invalid wedding instead of confirming" do
    patch wedding_path(wedding), params: { wedding: new_address.merge(title: "") }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).not_to include("Update the events too")
    expect(response.body).to include("wedding[title]")
  end

  it "re-renders the form for an invalid cover image without creating a blob" do
    file = Rack::Test::UploadedFile.new(StringIO.new("%PDF"), "application/pdf", original_filename: "c.pdf")
    expect {
      patch wedding_path(wedding), params: { wedding: new_address.merge(cover_image: file) }
    }.not_to change(ActiveStorage::Blob, :count)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "carries an uploaded cover image through the confirmation" do
    file = Rack::Test::UploadedFile.new(StringIO.new("img"), "image/webp", original_filename: "c.webp")
    patch wedding_path(wedding), params: { wedding: new_address.merge(cover_image: file) }
    signed_id = response.body[/name="wedding\[cover_image\]"[^>]*value="([^"]+)"|value="([^"]+)"[^>]*name="wedding\[cover_image\]"/, 1] ||
                response.body[/value="([^"]+)"[^>]*name="wedding\[cover_image\]"/, 1]
    expect(signed_id).to be_present
    patch wedding_path(wedding), params: { wedding: new_address.merge(cover_image: signed_id), apply_to_events: "yes" }
    expect(wedding.reload.cover_image).to be_attached
  end

  it "enqueues once when yes is submitted twice" do
    expect {
      2.times { patch wedding_path(wedding), params: { wedding: new_address, apply_to_events: "yes" } }
    }.to have_enqueued_job(VenueChangeNoticeJob).once
  end
end
