# One browser a family logged in from with a verified phone number. It is
# re-checked on every request: it stops working when the number leaves the
# family, the family or wedding is removed, or 90 days pass without use.
class GuestSession < ApplicationRecord
  LIFETIME = 90.days
  SEEN_INTERVAL = 1.hour

  belongs_to :wedding
  belongs_to :household
  has_many :push_subscriptions, dependent: :delete_all

  def usable?
    wedding.discarded_at.nil? && household.discarded_at.nil? &&
      household.login_numbers.include?(phone) && last_seen_at > LIFETIME.ago
  end

  def seen!
    update_column(:last_seen_at, Time.current) if last_seen_at < SEEN_INTERVAL.ago
  end
end
