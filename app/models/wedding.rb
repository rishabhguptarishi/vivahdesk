class Wedding < ApplicationRecord
  SIDES = %i[bride groom both].freeze

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :member_invites, dependent: :destroy
  has_many :events, -> { order(:position, :id) }, dependent: :destroy
  has_many :households, dependent: :destroy
  has_one_attached :cover_image

  attr_readonly :slug

  normalizes :bride_side_label, :groom_side_label, with: ->(label) { label.strip.presence }

  before_validation :generate_slug, on: :create

  validates :title, :starts_on, :ends_on, presence: true
  validates :slug, presence: true, uniqueness: true
  validates :whatsapp_template, length: { maximum: 1000 }
  validate :time_zone_known
  validates :default_locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }
  validate :ends_on_not_before_starts_on

  scope :kept, -> { where(discarded_at: nil) }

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
