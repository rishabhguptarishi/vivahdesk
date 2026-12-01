# Daily: drops guest sessions unused for 90 days (their push subscriptions go
# with them by the foreign key's cascade), phone codes a day past expiry and
# declined requests decided over 30 days ago. Batched deletes, no callbacks.
class GuestCleanupJob < ApplicationJob
  DECLINED_KEEP = 30.days

  queue_as :default

  def perform
    GuestSession.where(last_seen_at: ...GuestSession::LIFETIME.ago).in_batches.delete_all
    PhoneLoginCode.where(expires_at: ...1.day.ago).in_batches.delete_all
    GuestRequest.where(status: "declined", decided_at: ...DECLINED_KEEP.ago).in_batches.delete_all
  end
end
