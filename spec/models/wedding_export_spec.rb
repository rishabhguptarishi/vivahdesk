require "rails_helper"

RSpec.describe WeddingExport do
  include ActiveJob::TestHelper

  let(:wedding) { create(:wedding) }
  let(:user) { create(:user) }
  let(:export) do
    described_class.create!(wedding:, requested_by: user).tap do |e|
      e.archive.attach(io: StringIO.new("zip"), filename: "a.zip", content_type: "application/zip")
    end
  end

  describe "#purge_now!" do
    it "removes the row and attachment, and leaves the file to a retried job instead of purging inline" do
      blob = export.archive.blob
      export.purge_now!

      expect(described_class.where(id: export.id)).not_to exist
      expect(ActiveStorage::Attachment.where(blob_id: blob.id)).not_to exist
      expect(ActiveStorage::Blob.where(id: blob.id)).to exist
      expect(PurgeStoredFileJob).to have_been_enqueued.with(blob.id)
    end

    it "never purges the file inline" do
      export
      expect_any_instance_of(ActiveStorage::Attached::One).not_to receive(:purge)
      export.purge_now!
    end

    it "leaves the blob row for the sweep when the file delete fails" do
      blob = export.archive.blob
      export.purge_now!
      allow_any_instance_of(ActiveStorage::Blob).to receive(:delete).and_raise("storage down")

      job = queue_adapter.enqueued_jobs.find { |j| j["job_class"] == "PurgeStoredFileJob" }
      ActiveJob::Base.execute(job) # retry_on re-enqueues instead of raising
      expect(queue_adapter.enqueued_jobs.count { |j| j["job_class"] == "PurgeStoredFileJob" }).to eq(2)
      expect(ActiveStorage::Blob.where(id: blob.id)).to exist
      expect(ActiveStorage::Blob.unattached).to include(blob)
    end

    it "works for an export with no file" do
      bare = described_class.create!(wedding:, requested_by: user)
      expect { bare.purge_now! }.not_to raise_error
      expect(described_class.where(id: bare.id)).not_to exist
    end
  end
end
