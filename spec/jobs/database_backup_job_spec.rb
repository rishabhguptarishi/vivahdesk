require "rails_helper"
require "aws-sdk-s3"
require "zlib"

RSpec.describe DatabaseBackupJob do
  let(:url) { "postgres://dbuser:s3cretpw@db.internal:5432/wedding_prod?sslmode=require" }
  let(:client) { Aws::S3::Client.new(stub_responses: true, region: "auto", access_key_id: "k", secret_access_key: "s") }
  let(:ok) { instance_double(Process::Status, success?: true, exitstatus: 0) }
  let(:calls) { [] }
  let(:shell) do
    lambda do |env, argv|
      calls << { env:, argv: }
      File.write(argv.find { |a| a.start_with?("--file=") }.delete_prefix("--file="), "-- SQL DUMP --")
      [ "", "", ok ]
    end
  end
  let(:now) { Time.utc(2027, 3, 4, 3, 7) }

  def run(**opts)
    described_class.new.perform(client:, shell:, database_url: url, bucket: "bucket", now:, **opts)
  end

  def existing(*keys)
    client.stub_responses(:list_objects_v2, contents: keys.map { |k| { key: k } }, is_truncated: false)
  end

  def requests(name) = client.api_requests.select { |r| r[:operation_name] == name }.map { |r| r[:params] }

  let(:uploads) { [] }

  before { existing }

  # The file handle is closed once the upload returns, so read it in the stub.
  def capture_uploads
    client.stub_responses(:put_object, lambda { |ctx|
      uploads << ctx.params.slice(:bucket, :key).merge(content: ctx.params[:body].read)
      {}
    })
  end

  it "runs pg_dump with the connection in the environment, never in argv" do
    run

    expect(calls.size).to eq(1)
    call = calls.first
    expect(call[:argv].first).to eq("pg_dump")
    expect(call[:argv].join(" ")).not_to include("s3cretpw")
    expect(call[:argv].join(" ")).not_to include("postgres://")
    expect(call[:env]).to include("PGHOST" => "db.internal", "PGPORT" => "5432", "PGUSER" => "dbuser",
                                  "PGPASSWORD" => "s3cretpw", "PGDATABASE" => "wedding_prod",
                                  "PGSSLMODE" => "require")
  end

  it "uploads one gzipped object under backups/ named by UTC timestamp" do
    capture_uploads
    run

    expect(uploads.size).to eq(1)
    expect(uploads.first).to include(bucket: "bucket", key: "backups/2027-03-04-0307.sql.gz")
    expect(Zlib.gunzip(uploads.first[:content])).to eq("-- SQL DUMP --")
  end

  it "keeps only the newest 14 backups" do
    old = (1..16).map { |d| format("backups/2027-02-%02d-0300.sql.gz", d) }
    existing(*old, "backups/2027-03-04-0307.sql.gz", "backups/notes.txt")

    run

    deleted = requests(:delete_objects).flat_map { |p| p[:delete][:objects].map { |o| o[:key] } }
    expect(deleted).to match_array(old.first(3))
  end

  it "deletes nothing when there are 14 or fewer" do
    existing(*(1..14).map { |d| format("backups/2027-02-%02d-0300.sql.gz", d) })

    run

    expect(requests(:delete_objects)).to be_empty
  end

  it "raises, and uploads nothing, when pg_dump exits non-zero" do
    failed = instance_double(Process::Status, success?: false, exitstatus: 1)
    shell = ->(_env, _argv) { [ "", "pg_dump: error: password s3cretpw rejected for #{url}", failed ] }

    expect {
      described_class.new.perform(client:, shell:, database_url: url, bucket: "bucket", now:)
    }.to raise_error(DatabaseBackupJob::DumpFailed) { |e|
      expect(e.message).to include("exit 1")
      expect(e.message).not_to include("s3cretpw")
      expect(e.message).not_to include(url)
    }
    expect(requests(:put_object)).to be_empty
  end

  it "raises when DATABASE_URL is missing" do
    expect {
      described_class.new.perform(client:, shell:, database_url: nil, bucket: "bucket", now:)
    }.to raise_error(DatabaseBackupJob::NotConfigured)
  end

  it "never logs the database URL or password" do
    io = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    begin
      run
    ensure
      Rails.logger = original
    end

    expect(io.string).to include("backups/2027-03-04-0307.sql.gz")
    expect(io.string).not_to include("s3cretpw")
    expect(io.string).not_to include("postgres://")
  end
end
