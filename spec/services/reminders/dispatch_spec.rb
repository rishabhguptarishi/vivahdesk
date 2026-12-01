require "rails_helper"

RSpec.describe Reminders::Dispatch do
  let(:now) { Time.utc(2027, 2, 10, 12, 0) }
  let(:wedding) { create(:wedding, time_zone: "Asia/Kolkata") }
  let(:starts_at) { now + 30.minutes }
  let!(:event) { create(:event, wedding:, name: "Sangeet", venue_name: "Grand Hall", starts_at:, remind_minutes_before: 30, visible_to_guests: true) }
  let!(:household) { create(:household, wedding:, response: "attending", locale: "en") }
  let(:provider) { instance_double(Whatsapp::LogOnly, send_template: true) }
  let(:push_results) { :sent }

  before do
    allow(Rails.configuration.x).to receive(:vapid).and_return({ public_key: "pub", private_key: "priv", subject: "mailto:a@example.com" })
    allow(Whatsapp::LogOnly).to receive(:new).and_return(provider)
    allow(Push::Sender).to receive(:deliver) { push_results }
    create(:guest, household:, main_contact: true, phone: "+919876543210")
    subscribe(household)
  end

  def subscribe(household, path = SecureRandom.hex(4))
    PushSubscription.create!(household:, endpoint: "https://fcm.googleapis.com/fcm/send/#{path}", p256dh: "p" * 87, auth: "a" * 22)
  end

  def dispatch(at = now) = described_class.call(now: at)

  it "sends push and WhatsApp inside the window and returns the number of sends" do
    expect(dispatch).to eq(2)
    expect(Push::Sender).to have_received(:deliver).once
    expect(provider).to have_received(:send_template).with(
      to: "+919876543210", template: "event_reminder", locale: "en",
      params: [ "Sangeet", "6:00 PM", "Grand Hall", household.wedding.invite_url ]
    )
    expect(EventReminder.where(event:, household:).pluck(:channel)).to contain_exactly("push", "whatsapp")
  end

  it "writes the push message in the household's language and the wedding's time zone" do
    household.update!(locale: "hi")
    dispatch
    expect(Push::Sender).to have_received(:deliver).with(anything, title: "Sangeet", body: "Sangeet शाम 6:00 बजे Grand Hall में शुरू होगा।", url: household.wedding.invite_url)
  end

  it "uses natural Hindi wording by time of day" do
    household.update!(locale: "hi")
    {
      Time.utc(2027, 2, 10, 3, 30) => "सुबह 9:00 बजे",      # 09:00 IST
      Time.utc(2027, 2, 10, 7, 0) => "दोपहर 12:30 बजे",     # 12:30 IST
      Time.utc(2027, 2, 10, 15, 30) => "रात 9:00 बजे",      # 21:00 IST
      Time.utc(2027, 2, 9, 20, 30) => "रात 2:00 बजे"        # 02:00 IST
    }.each do |at, phrase|
      event.update_columns(starts_at: at)
      expect(Reminders::Message.new(event.reload, household, now: at - 30.minutes).text).to eq("Sangeet #{phrase} Grand Hall में शुरू होगा।")
    end
  end

  it "adds the date when the event is on another local day than the send time" do
    event.update_columns(starts_at: Time.utc(2027, 2, 12, 12, 30), remind_minutes_before: 3000)
    household.update!(locale: "hi")
    dispatch(Time.utc(2027, 2, 10, 12, 0))
    expect(Push::Sender).to have_received(:deliver).with(anything, hash_including(body: "Sangeet 12 फरवरी को शाम 6:00 बजे Grand Hall में शुरू होगा।"))
    expect(provider).to have_received(:send_template).with(hash_including(params: [ "Sangeet", "12 फरवरी, शाम 6:00 बजे", "Grand Hall", household.wedding.invite_url ]))
    household.update!(locale: "en")
    english = Reminders::Message.new(event.reload, household, now: Time.utc(2027, 2, 10, 12, 0))
    expect(english.text).to eq("Sangeet starts on 12 Feb at 6:00 PM at Grand Hall.")
  end

  it "decides 'another day' in the wedding's time zone, not UTC" do
    # 20:30 UTC on the 10th is 02:00 IST on the 11th; sending at 19:00 UTC (00:30 IST on the 11th) is the same local day.
    event.update_columns(starts_at: Time.utc(2027, 2, 10, 20, 30))
    same = Reminders::Message.new(event.reload, household, now: Time.utc(2027, 2, 10, 19, 0)).text
    expect(same).to eq("Sangeet starts at 2:00 AM at Grand Hall.")
  end

  it "omits the venue when there is none" do
    event.update!(venue_name: nil)
    dispatch
    expect(Push::Sender).to have_received(:deliver).with(anything, hash_including(body: "Sangeet starts at 6:00 PM."))
  end

  it "does nothing one minute before the window, sends on its edge, and nothing once the event has started" do
    expect(dispatch(now - 1.minute)).to eq(0)
    expect(dispatch(now)).to eq(2)
    EventReminder.delete_all
    expect(dispatch(starts_at)).to eq(0)
    expect(dispatch(starts_at + 1.minute)).to eq(0)
  end

  it "skips events with remind_minutes_before 0 and hidden events" do
    event.update!(remind_minutes_before: 0)
    expect(dispatch(starts_at - 1.minute)).to eq(0)
    event.update!(remind_minutes_before: 30, visible_to_guests: false)
    expect(dispatch).to eq(0)
  end

  it "skips pending and declined households" do
    household.update!(response: "declined")
    create(:household, wedding:, response: "pending")
    expect(dispatch).to eq(0)
  end

  it "skips discarded households and discarded weddings" do
    household.update_columns(discarded_at: Time.current)
    expect(dispatch).to eq(0)
    household.update_columns(discarded_at: nil)
    wedding.update_columns(discarded_at: Time.current)
    expect(dispatch).to eq(0)
  end

  it "respects the WhatsApp opt-out but still pushes" do
    household.update!(whatsapp_reminders: false)
    expect(dispatch).to eq(1)
    expect(provider).not_to have_received(:send_template)
  end

  it "sends no WhatsApp without any phone, and falls back to the household phone" do
    Guest.where(household:).update_all(phone: nil)
    expect(dispatch).to eq(1)
    expect(provider).not_to have_received(:send_template)
    EventReminder.delete_all
    household.update_columns(phone: "+919811111111")
    dispatch
    expect(provider).to have_received(:send_template).with(hash_including(to: "+919811111111"))
  end

  it "skips push without subscriptions and when push is not configured" do
    allow(Rails.configuration.x).to receive(:vapid).and_return({})
    expect(dispatch).to eq(1)
    expect(Push::Sender).not_to have_received(:deliver)
    expect(EventReminder.pluck(:channel)).to eq([ "whatsapp" ])
  end

  it "pushes to every subscribed device" do
    subscribe(household)
    dispatch
    expect(Push::Sender).to have_received(:deliver).twice
  end

  it "never sends twice, including after the start time is edited" do
    expect(dispatch).to eq(2)
    expect(dispatch).to eq(0)
    event.update!(starts_at: starts_at + 10.minutes)
    expect(dispatch).to eq(0)
    expect(EventReminder.count).to eq(2)
    expect(provider).to have_received(:send_template).once
  end

  it "keeps going when one household fails" do
    second = create(:household, wedding:, response: "attending")
    create(:guest, household: second, main_contact: true, phone: "+919822222222")
    allow(provider).to receive(:send_template).with(hash_including(to: "+919876543210")).and_raise("boom")
    allow(Rails.logger).to receive(:error)
    # household 1: push sent, WhatsApp raised; household 2: WhatsApp sent (no push device).
    expect(dispatch).to eq(2)
    expect(provider).to have_received(:send_template).with(hash_including(to: "+919822222222"))
    expect(EventReminder.where(household: second, channel: "whatsapp")).to exist
  end

  it "counts only deliveries that succeeded" do
    allow(Push::Sender).to receive(:deliver).and_return(:failed)
    allow(provider).to receive(:send_template).and_return(false)
    expect(dispatch).to eq(0)
    EventReminder.delete_all
    allow(Push::Sender).to receive(:deliver).and_return(:gone)
    allow(provider).to receive(:send_template).and_return(true)
    expect(dispatch).to eq(1)
  end

  it "skips WhatsApp, logging once and claiming nothing for it, when the provider class is missing" do
    allow(Rails.configuration.x).to receive(:whatsapp_provider).and_return("Whatsapp::Nope")
    second = create(:household, wedding:, response: "attending")
    create(:guest, household: second, main_contact: true, phone: "+919822222222")
    allow(Rails.logger).to receive(:error)

    expect(dispatch).to eq(1)

    expect(Rails.logger).to have_received(:error).with(/WhatsApp provider unavailable/).once
    expect(EventReminder.where(channel: "whatsapp")).not_to exist
    # Fixed config: the next run still sends the WhatsApp reminders.
    allow(Rails.configuration.x).to receive(:whatsapp_provider).and_return("Whatsapp::LogOnly")
    expect(dispatch).to eq(2)
    expect(EventReminder.where(channel: "whatsapp").count).to eq(2)
  end

  it "builds the message before claiming, so a failure there burns nothing" do
    allow(Reminders::Message).to receive(:new).and_raise("bad message")
    allow(Rails.logger).to receive(:error)
    expect(dispatch).to eq(0)
    expect(EventReminder.count).to eq(0)
  end

  describe "two simultaneous dispatches", :aggregate_failures do
    self.use_transactional_tests = false

    after do
      [ EventReminder, PushSubscription, Guest, Household, Event, Wedding ].each(&:delete_all)
    end

    it "send each reminder exactly once" do
      sends = Concurrent::AtomicFixnum.new(0)
      allow(Push::Sender).to receive(:deliver) { sends.increment; :sent }
      allow(provider).to receive(:send_template) { sends.increment; true }
      barrier = Concurrent::CyclicBarrier.new(2)
      threads = 2.times.map do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            barrier.wait
            described_class.call(now:)
          end
        end
      end
      totals = threads.map(&:value)
      expect(totals.sum).to eq(2)
      expect(sends.value).to eq(2)
      expect(EventReminder.where(event_id: event.id).group(:household_id, :channel).count.values).to eq([ 1, 1 ])
    end
  end
end
