# Daily: permanently removes weddings deleted more than 14 days ago, and
# export archives past their 24 hours. One wedding per transaction; a failure
# is logged and the rest of the batch carries on.
class PurgeWeddingJob < ApplicationJob
  UNATTACHED_GRACE = 2.days

  queue_as :default

  def perform
    Wedding.purgeable.find_each { |wedding| guarded("wedding #{wedding.id}") { wedding.purge_now! } }
    WeddingExport.expired.find_each { |export| guarded("export #{export.id}") { export.purge_now! } }
    sweep_unattached_blobs
  end

  private

  # Files whose purge failed or was never enqueued; the age keeps in-flight uploads safe.
  def sweep_unattached_blobs
    ActiveStorage::Blob.unattached.where(created_at: ..UNATTACHED_GRACE.ago).find_each do |blob|
      guarded("blob #{blob.id}") { PurgeStoredFileJob.perform_later(blob.id) }
    end
  end

  def guarded(label)
    yield
  rescue StandardError => e
    Rails.logger.error("PurgeWeddingJob: #{label} failed: #{e.class}: #{e.message}")
  end
end
