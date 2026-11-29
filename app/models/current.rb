class Current < ActiveSupport::CurrentAttributes
  attribute :session, :wedding, :membership
  delegate :user, to: :session, allow_nil: true
end
