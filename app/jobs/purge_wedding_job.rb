# Daily: permanently removes weddings deleted more than 14 days ago, and
# export archives past their 24 hours. One wedding per transaction; a failure
# is logged and the rest of the batch carries on.
class PurgeWeddingJob < ApplicationJob
  queue_as :default

  def perform
    Wedding.purgeable.find_each { |wedding| guarded("wedding #{wedding.id}") { wedding.purge_now! } }
    WeddingExport.expired.find_each { |export| guarded("export #{export.id}") { export.purge_now! } }
  end

  private

  def guarded(label)
    yield
  rescue StandardError => e
    Rails.logger.error("PurgeWeddingJob: #{label} failed: #{e.class}: #{e.message}")
  end
end
