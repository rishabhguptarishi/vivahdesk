class Wedding < ApplicationRecord
  SIDES = %i[bride groom both].freeze
  RESTORE_WINDOW = 14.days
  COVER_IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
  COVER_IMAGE_MAX_SIZE = 10.megabytes

  class RestoreExpired < StandardError; end

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :member_invites, dependent: :destroy
  has_many :events, -> { order(:position, :id) }, dependent: :destroy
  has_many :ask_questions, dependent: :delete_all
  has_many :households, dependent: :destroy
  has_many :guest_requests, dependent: :delete_all
  has_many :wedding_exports, dependent: :destroy
  has_many :vendors
  has_many :payments
  has_many :budget_lines
  has_many :checklist_tasks
  has_one_attached :cover_image

  attr_readonly :slug

  normalizes :bride_side_label, :groom_side_label, with: ->(label) { label.strip.presence }

  include NormalizedAddress

  before_validation :generate_slug, on: :create
  before_validation :generate_invite_token, on: :create

  validates :title, :starts_on, :ends_on, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :invite_token, presence: true, uniqueness: true
  validates :whatsapp_template, length: { maximum: 1000 }
  validate :time_zone_known
  validates :default_locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }
  validate :ends_on_not_before_starts_on
  validate :rsvp_deadline_in_range
  validate :cover_image_acceptable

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
      # Push subscriptions of these sessions go with them (on_delete: :cascade).
      GuestSession.where(wedding_id: id).delete_all
      GuestRequest.where(wedding_id: id).delete_all
      RsvpChange.where(wedding_id: id).delete_all
      EventReminder.where(event_id: Event.where(wedding_id: id).select(:id)).delete_all
      PushSubscription.where(household_id: households).delete_all
      TravelPlan.where(household_id: households).delete_all
      Guest.where(household_id: households).delete_all
      Household.where(wedding_id: id).delete_all
      MenuItem.where(event_id: Event.where(wedding_id: id).select(:id)).delete_all
      ChecklistTask.where(wedding_id: id).delete_all
      Payment.where(wedding_id: id).delete_all
      BudgetLine.where(wedding_id: id).delete_all
      VendorEvent.where(vendor_id: Vendor.where(wedding_id: id).select(:id)).delete_all
      Vendor.where(wedding_id: id).delete_all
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

  # The cover image, every export archive and every vendor file.
  def stored_blobs
    export_ids = WeddingExport.where(wedding_id: id).select(:id)
    vendor_ids = Vendor.where(wedding_id: id).select(:id)
    ActiveStorage::Blob.where(id: ActiveStorage::Attachment
      .where(record_type: "Wedding", record_id: id)
      .or(ActiveStorage::Attachment.where(record_type: "WeddingExport", record_id: export_ids))
      .or(ActiveStorage::Attachment.where(record_type: "Vendor", record_id: vendor_ids))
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

  # Guests must reply by the day the wedding starts. A past date is allowed:
  # it is how an organizer closes replies early.
  def rsvp_deadline_in_range
    return unless starts_on && rsvp_deadline_on && rsvp_deadline_on > starts_on

    errors.add(:rsvp_deadline_on, :on_or_before_start)
  end

  def cover_image_acceptable
    return unless cover_image.attached?

    blob = cover_image.blob
    errors.add(:cover_image, :content_type) unless COVER_IMAGE_TYPES.include?(blob.content_type)
    errors.add(:cover_image, :too_large, size: COVER_IMAGE_MAX_SIZE / 1.megabyte) if blob.byte_size > COVER_IMAGE_MAX_SIZE
  end
end
