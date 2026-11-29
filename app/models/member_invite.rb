class MemberInvite < ApplicationRecord
  LIFETIME = 7.days

  class Invalid < StandardError; end
  class Used < Invalid; end
  class Expired < Invalid; end
  class WrongEmail < Invalid; end
  class AlreadyMember < Invalid; end

  belongs_to :wedding
  belongs_to :invited_by, class_name: "User"

  # The plain token exists only on the instance that created it (for the emailed link).
  attr_reader :token

  normalizes :email, with: ->(email) { email.strip.downcase }

  before_validation :generate_token, on: :create

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :role, inclusion: { in: Membership::ROLES }
  validates :token_digest, :expires_at, presence: true

  scope :pending, -> { where(accepted_at: nil).where("expires_at > ?", Time.current) }

  def self.digest(token) = Digest::SHA256.hexdigest(token.to_s)

  def self.find_by_token(token)
    return if token.blank?

    find_by(token_digest: digest(token))
  end

  # Locks the invite row so two concurrent accepts cannot both succeed.
  def accept!(user)
    with_lock do
      raise Used if accepted_at
      raise Expired if expires_at <= Time.current
      raise WrongEmail unless user.email == email
      raise AlreadyMember if wedding.memberships.exists?(user: user)

      update!(accepted_at: Time.current)
      wedding.memberships.create!(user: user, role: role)
    end
  end

  private

  def generate_token
    @token = SecureRandom.urlsafe_base64(32)
    self.token_digest = self.class.digest(@token)
    self.expires_at ||= LIFETIME.from_now
  end
end
