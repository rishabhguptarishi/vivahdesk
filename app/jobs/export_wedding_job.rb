class ExportWeddingJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError

  def perform(export)
    path = Weddings::Exporter.call(export.wedding)
    File.open(path) do |file|
      export.archive.attach(io: file, filename: "#{export.wedding.slug}-#{Date.current.iso8601}.zip",
                            content_type: "application/zip")
    end
    WeddingExportMailer.ready(export).deliver_now
  ensure
    FileUtils.rm_rf(path.dirname) if path
  end
end
