class Membership < ApplicationRecord
  ROLES = %w[owner organizer bride groom].freeze

  belongs_to :user
  belongs_to :wedding

  validates :role, inclusion: { in: ROLES }
  validates :user_id, uniqueness: { scope: :wedding_id }

  def owner? = role == "owner"

  def last_owner?
    owner? && !wedding.memberships.where(role: "owner").where.not(id: id).exists?
  end
end
