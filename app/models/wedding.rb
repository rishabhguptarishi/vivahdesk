class Wedding < ApplicationRecord
  SIDES = %i[bride groom both].freeze
  RESTORE_WINDOW = 14.days

  class RestoreExpired < StandardError; end

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :member_invites, dependent: :destroy
  has_many :events, -> { order(:position, :id) }, dependent: :destroy
  has_many :ask_questions, dependent: :delete_all
  has_many :households, dependent: :destroy
  has_many :wedding_exports, dependent: :destroy
  has_one_attached :cover_image

  attr_readonly :slug

  normalizes :bride_side_label, :groom_side_label, with: ->(label) { label.strip.presence }

  before_validation :generate_slug, on: :create
  before_validation :generate_invite_token, on: :create

  validates :title, :starts_on, :ends_on, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :invite_token, presence: true, uniqueness: true
  validates :whatsapp_template, length: { maximum: 1000 }
  validate :time_zone_known
  validates :default_locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }
  validate :ends_on_not_before_starts_on

  scope :kept, -> { where(discarded_at: nil) }
  # Deleted, but still inside the window in which the owner can undo it.
  scope :recently_deleted, -> { where("weddings.discarded_at > ?", RESTORE_WINDOW.ago) }
  # Deleted long enough ago that the daily job removes it for good.
  scope :purgeable, -> { where(discarded_at: ..RESTORE_WINDOW.ago) }

  # Hides the wedding at once (its guest links stop resolving with it).
  def soft_delete!
    update!(discarded_at: Time.current)
  end

  # The one place the public invite link is built.
  def invite_url
    config = Rails.configuration.x
    raise "APP_HOST is not set; it is required to build the invite link" if config.app_host.blank?

    "#{config.app_protocol}://#{config.app_host}/w/#{invite_token}"
  end

  # Rotates the invite link; the old link stops resolving.
  def regenerate_invite_token!
    generate_invite_token
    save!
  end

  def restore!
    raise RestoreExpired unless discarded_at && discarded_at > RESTORE_WINDOW.ago

    update!(discarded_at: nil)
  end

  # Permanently removes the wedding, every row it owns and its stored files.
  # Rows go with delete_all in foreign-key order: no per-record callbacks (Event
  # renumbering) and no readonly RsvpChange. Files are purged after commit.
  def purge_now!
    blobs = stored_blobs.to_a
    transaction do
      households = Household.where(wedding_id: id).select(:id)
      AskQuestion.where(wedding_id: id).delete_all
      PhoneLoginCode.where(wedding_id: id).delete_all
      # Plain SQL until the guest session and request models exist; push
      # subscriptions of these sessions go with them (on_delete: :cascade).
      %w[guest_requests guest_sessions].each do |table|
        self.class.connection.delete("DELETE FROM #{table} WHERE wedding_id = #{id.to_i}")
      end
      RsvpChange.where(wedding_id: id).delete_all
      EventReminder.where(event_id: Event.where(wedding_id: id).select(:id)).delete_all
      PushSubscription.where(household_id: households).delete_all
      TravelPlan.where(household_id: households).delete_all
      Guest.where(household_id: households).delete_all
      Household.where(wedding_id: id).delete_all
      MenuItem.where(event_id: Event.where(wedding_id: id).select(:id)).delete_all
      Event.where(wedding_id: id).delete_all
      MemberInvite.where(wedding_id: id).delete_all
      Membership.where(wedding_id: id).delete_all
      ActiveStorage::Attachment.where(blob_id: blobs.map(&:id)).delete_all
      WeddingExport.where(wedding_id: id).delete_all
      Wedding.where(id: id).delete_all
    end
    # One retried job per file; one failure can't strand the rest, and the daily
    # sweep (PurgeWeddingJob) catches any blob whose enqueue or retries failed.
    blobs.each { |blob| enqueue_purge(blob) }
  end

  # Kept families with a member whose login number is this E.164 phone.
  def households_for_phone(phone)
    households.kept.where(id: Guest.where(phone:).select(:household_id))
  end

  # End of the RSVP deadline date (23:59:59) in the wedding's time zone.
  def deadline_at
    return unless rsvp_deadline_on

    rsvp_deadline_on.in_time_zone(time_zone).end_of_day.change(usec: 0)
  end

  def rsvp_open?
    deadline_at.nil? || Time.current <= deadline_at
  end

  def side_label(side)
    side = side.to_sym
    raise ArgumentError, "unknown side: #{side}" unless SIDES.include?(side)

    custom = { bride: bride_side_label, groom: groom_side_label }[side]
    custom.presence || I18n.t("weddings.sides.#{side}")
  end

  private

  def enqueue_purge(blob)
    PurgeStoredFileJob.perform_later(blob.id)
  rescue StandardError => e
    Rails.logger.error("Wedding #{id}: could not enqueue purge of blob #{blob.id}: #{e.class}: #{e.message}")
  end

  # The cover image and every export archive.
  def stored_blobs
    export_ids = WeddingExport.where(wedding_id: id).select(:id)
    ActiveStorage::Blob.where(id: ActiveStorage::Attachment
      .where(record_type: "Wedding", record_id: id)
      .or(ActiveStorage::Attachment.where(record_type: "WeddingExport", record_id: export_ids))
      .select(:blob_id))
  end

  # Always server-generated; any assigned value is overwritten.
  def generate_invite_token
    self.invite_token = SecureRandom.urlsafe_base64(16)
  end

  def generate_slug
    return if slug.present?

    self.slug = "#{title.to_s.parameterize.presence || 'wedding'}-#{SecureRandom.alphanumeric(6).downcase}"
  end

  def time_zone_known
    errors.add(:time_zone, :inclusion) unless time_zone.present? && ActiveSupport::TimeZone[time_zone]
  end

  def ends_on_not_before_starts_on
    return unless starts_on && ends_on && ends_on < starts_on

    errors.add(:ends_on, :on_or_after_start)
  end
end
