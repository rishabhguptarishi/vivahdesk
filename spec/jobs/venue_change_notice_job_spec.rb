require "rails_helper"

RSpec.describe VenueChangeNoticeJob do
  class RecordingWhatsappProvider
    CALLS = []
    FAIL_FOR = []

    def send_template(to:, template:, params:, locale:)
      raise "boom #{to}" if FAIL_FOR.include?(to)
      CALLS << { to:, template:, params:, locale: }
      true
    end
  end

  let(:wedding) { create(:wedding, title: "Asha & Ravi", address: "New Palace, Jaipur") }
  let(:user) { create(:user, name: "Meera") }
  let!(:event) { create(:event, wedding:, visible_to_guests: true) }
  let!(:household) { create(:household, wedding:, response: "attending", locale: "en") }

  around do |example|
    original = Rails.configuration.x.whatsapp_provider
    Rails.configuration.x.whatsapp_provider = "RecordingWhatsappProvider"
    RecordingWhatsappProvider::CALLS.clear
    RecordingWhatsappProvider::FAIL_FOR.clear
    example.run
  ensure
    Rails.configuration.x.whatsapp_provider = original
  end

  before do
    allow(Push).to receive(:enabled?).and_return(true)
    allow(Push::Sender).to receive(:deliver).and_return(:sent)
    create(:guest, household:, main_contact: true, phone: "+919876543210")
  end

  def perform(event_ids = [ event.id ], wedding_id: wedding.id, user_id: user.id, address: "New Palace, Jaipur")
    described_class.perform_now(wedding_id, event_ids, user_id, address)
  end

  it "sends one WhatsApp template to an attending household" do
    perform
    expect(RecordingWhatsappProvider::CALLS).to eq([
      { to: "+919876543210", template: "venue_changed", locale: "en",
        params: [ "Asha & Ravi", "New Palace, Jaipur", wedding.invite_url ] }
    ])
  end

  it "tells families the address it was given, not the wedding's current one" do
    create(:push_subscription, household:)
    wedding.update!(address: "Later Address, Delhi")
    perform
    expect(RecordingWhatsappProvider::CALLS.sole[:params]).to eq([ "Asha & Ravi", "New Palace, Jaipur", wedding.invite_url ])
    expect(Push::Sender).to have_received(:deliver).with(anything, hash_including(body: a_string_including("New Palace, Jaipur")))
    expect(RsvpChange.where(kind: "venue_changed").sole.new_value).to eq("New Palace, Jaipur")
  end

  it "skips pending, declined and discarded households" do
    { "pending" => "+919833333333", "declined" => "+919844444444" }.each do |response, phone|
      other = create(:household, wedding:, response:)
      create(:guest, household: other, main_contact: true, phone:)
    end
    gone = create(:household, wedding:, response: "attending", discarded_at: Time.current)
    create(:guest, household: gone, main_contact: true, phone: "+919811111111")
    perform
    expect(RecordingWhatsappProvider::CALLS.map { _1[:to] }).to eq([ "+919876543210" ])
    expect(RsvpChange.where(kind: "venue_changed").pluck(:household_id)).to eq([ household.id ])
  end

  it "still pushes when WhatsApp reminders are off for the household" do
    household.update!(whatsapp_reminders: false)
    create(:push_subscription, household:)
    perform
    expect(RecordingWhatsappProvider::CALLS).to be_empty
    expect(Push::Sender).to have_received(:deliver).once
  end

  it "pushes the title and the new address in the household's language" do
    household.update!(locale: "hi")
    create(:push_subscription, household:)
    perform
    expect(Push::Sender).to have_received(:deliver).with(
      anything,
      title: I18n.t("venue_change.push_title", locale: :hi),
      body: I18n.t("venue_change.message", locale: :hi, wedding: "Asha & Ravi", address: "New Palace, Jaipur", link: wedding.invite_url),
      url: wedding.invite_url
    )
    expect(I18n.t("venue_change.push_title", locale: :en)).to eq("Venue changed")
  end

  it "records a venue_changed change for each notified household" do
    perform
    expect(RsvpChange.where(kind: "venue_changed").sole).to have_attributes(
      household:, wedding:, new_value: "New Palace, Jaipur", actor_label: "Meera"
    )
  end

  it "keeps going when the provider fails for one household and does not log the phone" do
    other = create(:household, wedding:, response: "attending")
    create(:guest, household: other, main_contact: true, phone: "+919822222222")
    RecordingWhatsappProvider::FAIL_FOR << "+919876543210"
    io = StringIO.new
    allow(Rails.logger).to receive(:error) { |msg| io << msg }
    perform
    expect(RecordingWhatsappProvider::CALLS.map { _1[:to] }).to eq([ "+919822222222" ])
    expect(io.string).not_to include("9876543210")
  end

  it "does nothing for a deleted or missing wedding, or a missing user" do
    wedding.soft_delete!
    perform
    expect(RecordingWhatsappProvider::CALLS).to be_empty
    wedding.update!(discarded_at: nil)
    perform(user_id: 0)
    perform(wedding_id: 0)
    expect(RecordingWhatsappProvider::CALLS).to be_empty
    expect(RsvpChange.where(kind: "venue_changed")).to be_empty
  end

  it "does nothing when none of the events is still visible to guests" do
    event.update!(visible_to_guests: false)
    perform
    perform([ 0 ])
    expect(RecordingWhatsappProvider::CALLS).to be_empty
  end
end
