require "aws-sdk-s3"
require "open3"
require "tmpdir"
require "uri"
require "zlib"

# Nightly: pg_dump the database, gzip it, upload it to the R2 bucket under
# backups/YYYY-MM-DD-HHMM.sql.gz, and keep only the newest KEEP backups.
#
# The connection details reach pg_dump through its environment (PG* variables
# derived from DATABASE_URL), never argv, so neither the URL nor the password
# appears in a process list or a log line. A failed dump raises so Solid Queue
# records the failure.
class DatabaseBackupJob < ApplicationJob
  KEEP = 14
  PREFIX = "backups/"
  KEY_FORMAT = /\Abackups\/\d{4}-\d{2}-\d{2}-\d{4}\.sql\.gz\z/

  class NotConfigured < StandardError; end
  class DumpFailed < StandardError; end

  queue_as :default

  # client, shell, database_url, bucket and now are injectable for specs.
  def perform(client: nil, shell: nil, database_url: ENV["DATABASE_URL"], bucket: ENV["R2_BUCKET"], now: Time.current)
    raise NotConfigured, "DATABASE_URL is not set" if database_url.blank?
    raise NotConfigured, "R2_BUCKET is not set" if bucket.blank?

    client ||= build_client
    key = "#{PREFIX}#{now.utc.strftime('%Y-%m-%d-%H%M')}.sql.gz"

    Dir.mktmpdir("db-backup") do |dir|
      archive = dump_and_compress(dir, database_url, shell || method(:run_pg_dump))
      File.open(archive, "rb") { |file| client.put_object(bucket:, key:, body: file, content_type: "application/gzip") }
      Rails.logger.info("DatabaseBackupJob: uploaded #{key} (#{File.size(archive)} bytes)")
    end

    pruned = prune(client, bucket)
    Rails.logger.info("DatabaseBackupJob: pruned #{pruned} old backup(s)") if pruned.positive?
  end

  private

  def build_client
    Aws::S3::Client.new(
      access_key_id: ENV.fetch("R2_ACCESS_KEY_ID"),
      secret_access_key: ENV.fetch("R2_SECRET_ACCESS_KEY"),
      endpoint: ENV.fetch("R2_ENDPOINT"),
      region: "auto",
      force_path_style: true
    )
  end

  def dump_and_compress(dir, database_url, shell)
    plain = File.join(dir, "dump.sql")
    _out, err, status = shell.call(pg_env(database_url), [ "pg_dump", "--no-owner", "--no-privileges", "--file=#{plain}" ])
    unless status.success?
      raise DumpFailed, "pg_dump failed (exit #{status.exitstatus}): #{scrub(err, database_url)}".strip
    end

    gzipped = "#{plain}.gz"
    Zlib::GzipWriter.open(gzipped) { |gz| File.open(plain, "rb") { |f| IO.copy_stream(f, gz) } }
    gzipped
  end

  def run_pg_dump(env, argv)
    Open3.capture3(env, *argv)
  end

  # PGDATABASE does not accept a URL, so split it into the libpq variables.
  def pg_env(database_url)
    uri = URI.parse(database_url)
    params = URI.decode_www_form(uri.query.to_s).to_h
    {
      "PGHOST" => uri.host, "PGPORT" => uri.port&.to_s, "PGUSER" => decode(uri.user),
      "PGPASSWORD" => decode(uri.password), "PGDATABASE" => decode(uri.path.to_s.delete_prefix("/")),
      "PGSSLMODE" => params["sslmode"]
    }.compact
  end

  def decode(value) = value && URI.decode_www_form_component(value)

  # Error text from pg_dump can echo connection details; drop any secret.
  def scrub(text, database_url)
    secrets = [ database_url, *pg_env(database_url).values_at("PGPASSWORD") ].compact_blank
    secrets.reduce(text.to_s.strip) { |memo, secret| memo.gsub(secret, "[FILTERED]") }.truncate(500)
  end

  def prune(client, bucket)
    keys = client.list_objects_v2(bucket:, prefix: PREFIX).flat_map { |page| page.contents.map(&:key) }
    stale = keys.grep(KEY_FORMAT).sort.reverse.drop(KEEP)
    stale.each_slice(1000) do |batch|
      client.delete_objects(bucket:, delete: { objects: batch.map { |k| { key: k } }, quiet: true })
    end
    stale.size
  end
end
