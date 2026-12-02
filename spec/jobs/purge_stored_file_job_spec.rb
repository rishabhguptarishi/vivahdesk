require "rails_helper"

RSpec.describe PurgeStoredFileJob do
  include ActiveJob::TestHelper

  let!(:blob) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new("data"), filename: "x.zip") }

  it "keeps the row when the file delete fails, and a later attempt removes file and row" do
    key = blob.key
    calls = 0
    allow_any_instance_of(ActiveStorage::Blob).to receive(:delete).and_wrap_original do |original, *args|
      calls += 1
      raise "storage down" if calls == 1

      original.call(*args)
    end

    expect { described_class.perform_now(blob.id) }.to have_enqueued_job(described_class).with(blob.id)
    expect(ActiveStorage::Blob.where(id: blob.id)).to exist

    described_class.perform_now(blob.id)
    expect(ActiveStorage::Blob.where(id: blob.id)).not_to exist
    expect(ActiveStorage::Blob.service.exist?(key)).to be(false)
  end

  it "tolerates a file that is already gone" do
    ActiveStorage::Blob.service.delete(blob.key)
    described_class.perform_now(blob.id)
    expect(ActiveStorage::Blob.where(id: blob.id)).not_to exist
  end

  it "does nothing to an attached blob" do
    image = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("img"), filename: "c.png", content_type: "image/png")
    create(:wedding).cover_image.attach(image)
    described_class.perform_now(image.id)
    expect(ActiveStorage::Blob.where(id: image.id)).to exist
  end

  it "discards when the blob is already gone" do
    expect { described_class.perform_now(0) }.not_to raise_error
  end
end
