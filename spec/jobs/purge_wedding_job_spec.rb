require "rails_helper"

RSpec.describe PurgeWeddingJob do
  include ActiveSupport::Testing::TimeHelpers

  def build_wedding(title)
    wedding = create(:wedding, title:)
    user = create(:user)
    create(:membership, user:, wedding:)
    MemberInvite.create!(wedding:, invited_by: user, email: "x@example.com", role: "organizer",
                         token_digest: SecureRandom.hex(8), expires_at: 1.day.from_now)
    event = create(:event, wedding:)
    create(:event, wedding:)
    household = create(:household, wedding:)
    guest = create(:guest, household:)
    create(:event_invitation, household:, event:)
    Rsvps::Record.call(guest:, event:, status: "attending", source: "organizer", actor: user)
    RsvpChange.create!(wedding:, household:, kind: "token_regenerated", actor_label: "x")
    wedding.cover_image.attach(io: StringIO.new("img"), filename: "c.png", content_type: "image/png")
    WeddingExport.create!(wedding:, requested_by: user).tap do |export|
      export.archive.attach(io: StringIO.new("zip"), filename: "a.zip", content_type: "application/zip")
    end
    wedding
  end

  def counts(wedding)
    { memberships: Membership.where(wedding_id: wedding.id).count,
      invites: MemberInvite.where(wedding_id: wedding.id).count,
      events: Event.where(wedding_id: wedding.id).count,
      households: Household.where(wedding_id: wedding.id).count,
      guests: Guest.joins(:household).where(households: { wedding_id: wedding.id }).count,
      invitations: EventInvitation.joins(:household).where(households: { wedding_id: wedding.id }).count,
      rsvps: Rsvp.joins(:event).where(events: { wedding_id: wedding.id }).count,
      changes: RsvpChange.where(wedding_id: wedding.id).count,
      exports: WeddingExport.where(wedding_id: wedding.id).count,
      wedding: Wedding.where(id: wedding.id).count }
  end

  it "purges a wedding discarded 15 days ago: every row and stored file, nothing else" do
    doomed = build_wedding("Doomed")
    other = build_wedding("Other")
    # Its export is past 24 hours by day 15, so the job rightly removes that one.
    before_other = counts(other).except(:exports)
    doomed.soft_delete!

    travel_to(15.days.from_now) { described_class.perform_now }

    expect(counts(doomed).values.uniq).to eq([ 0 ])
    expect(counts(other).except(:exports)).to eq(before_other)
    # Only the other wedding's cover remains (its export archive had also expired).
    expect(ActiveStorage::Blob.pluck(:filename).map(&:to_s)).to eq([ "c.png" ])
    expect(ActiveStorage::Attachment.where(record_type: "Wedding", record_id: other.id).count).to eq(1)
  end

  it "leaves a wedding discarded 13 days ago and a kept wedding alone" do
    young = build_wedding("Young")
    kept = build_wedding("Kept")
    young.soft_delete!
    travel_to(13.days.from_now) { described_class.perform_now }
    expect(Wedding.where(id: [ young.id, kept.id ]).count).to eq(2)
  end

  it "continues past a failure on one wedding" do
    first = build_wedding("First")
    second = build_wedding("Second")
    [ first, second ].each(&:soft_delete!)
    allow_any_instance_of(Wedding).to receive(:purge_now!).and_wrap_original do |original, *args|
      raise "boom" if original.receiver.id == first.id

      original.call(*args)
    end
    allow(Rails.logger).to receive(:error)

    travel_to(15.days.from_now) { described_class.perform_now }

    expect(Wedding.where(id: first.id)).to exist
    expect(Wedding.where(id: second.id)).not_to exist
    expect(Rails.logger).to have_received(:error).with(/#{first.id}.*boom/m)
  end

  it "purges expired exports (row and file) but not live ones" do
    wedding = build_wedding("Exports")
    live = WeddingExport.create!(wedding:, requested_by: wedding.users.first)
    expired = wedding.wedding_exports.first
    expect(expired.archive).to be_attached

    travel_to(25.hours.from_now) do
      live.update_columns(expires_at: 1.hour.from_now)
      described_class.perform_now
    end

    expect(WeddingExport.where(id: expired.id)).not_to exist
    expect(WeddingExport.where(id: live.id)).to exist
    expect(ActiveStorage::Blob.where(filename: "a.zip")).not_to exist
  end

  it "is scheduled daily in production" do
    config = YAML.safe_load(ERB.new(Rails.root.join("config/recurring.yml").read).result, aliases: true)
    expect(config.dig("production", "purge_deleted_weddings")).to include("class" => "PurgeWeddingJob", "schedule" => "every day at 3am")
  end
end
