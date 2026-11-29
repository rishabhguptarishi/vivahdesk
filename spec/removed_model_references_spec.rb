require "rails_helper"

# The per-event RSVP model is gone; nothing may point at it again.
RSpec.describe "removed per-event RSVP model" do
  it "is not referenced in app, config, lib or the seeds" do
    pattern = /\b(Rsvp|EventInvitation|SubmitRsvp)\b|Rsvps::|seats_allowed|meal_preference|dietary_notes|event_invitations|\brsvps\b/
    files = Dir[Rails.root.join("{app,config,lib}/**/*.{rb,erb,yml,rake}").to_s] + [ Rails.root.join("db/seeds.rb").to_s ]
    hits = files.select { |path| File.file?(path) && File.read(path).match?(pattern) }
    # i18n key scopes and routes named "rsvps" for the guest page are fine.
    hits = hits.reject { |path| path.match?(%r{config/locales/|views/guest/rsvps/|guest/rsvps_controller}) }
    offending = hits.flat_map do |path|
      File.readlines(path).each_with_index.filter_map { |line, i| "#{path}:#{i + 1}" if line.match?(pattern) && !line.match?(/guest\.rsvps\.|guest\/rsvps|rsvps#/) }
    end
    expect(offending).to be_empty
  end

  it "has no tables or columns left" do
    conn = ActiveRecord::Base.connection
    expect(conn.tables).not_to include("rsvps", "event_invitations")
    expect(conn.column_exists?(:households, :seats_allowed)).to be(false)
    expect(conn.column_exists?(:guests, :meal_preference)).to be(false)
    expect(conn.column_exists?(:guests, :dietary_notes)).to be(false)
    expect(conn.column_exists?(:rsvp_changes, :rsvp_id)).to be(false)
  end
end
