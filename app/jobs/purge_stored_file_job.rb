# Removes one stored file and then its blob row. The file goes first, so any
# failure leaves the row in place: the job retries, and the daily sweep in
# PurgeWeddingJob finds the row again if the retries run out.
class PurgeStoredFileJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 10
  discard_on ActiveRecord::RecordNotFound

  def perform(blob_id)
    blob = ActiveStorage::Blob.find(blob_id)
    return if blob.attachments.exists?

    blob.delete # the file (and variants); a missing file is not an error
    blob.destroy!
  end
end
