require "rails_helper"

# The per-event RSVP model is gone; nothing may point at it again.
RSpec.describe "removed per-event RSVP model" do
  PATTERN = /\b(Rsvp|EventInvitation|SubmitRsvp)\b|Rsvps::|seats_allowed|meal_preference|dietary_notes|event_invitations|\brsvps\b/

  # Deliberate mentions, as exact [file, line text] pairs. The guest page keeps
  # its "guest.rsvps" translation scope and "guest/rsvps" view folder; a few
  # specs assert the old names are absent.
  ALLOWED = [
    [ "app/controllers/guest/rsvps_controller.rb", 'render "guest/rsvps/invalid"' ],
    [ "app/views/weddings/rsvp_entries/edit.html.erb", 'render "guest/rsvps/response_form"' ],
    [ "app/views/weddings/arrivals/index.html.erb", 't("guest.rsvps.travel_fields.modes.' ],
    [ "app/helpers/travel_helper.rb", 't("guest.rsvps.travel_fields.modes.' ],
    [ "app/helpers/travel_helper.rb", 't("guest.rsvps.travel_line.' ],
    [ "app/views/guest/rsvps/_response_form.html.erb", 'render "guest/rsvps/' ],
    [ "app/views/guest/rsvps/_member_fields.html.erb", 'render "guest/rsvps/travel_fields"' ],
    [ "app/views/guest/rsvps/_event.html.erb", 't("guest.rsvps.' ],
    [ "config/routes.rb", "guest/rsvps#" ],
    [ "spec/requests/guest_list_spec.rb", 'not_to include("seats_allowed", "event_ids")' ],
    [ "spec/services/weddings/exporter_spec.rb", "rsvps.csv" ],
    [ "spec/services/weddings/exporter_spec.rb", 'not_to include("seats_allowed", "events")' ],
    [ "spec/services/weddings/exporter_spec.rb", 'not_to include("meal_preference", "dietary_notes")' ],
    [ "spec/services/weddings/exporter_spec.rb", "has no per-event rsvps file" ]
  ].freeze

  it "is not referenced in app, config, lib, db/seeds or spec" do
    root = Rails.root
    files = Dir[root.join("{app,config,lib,spec}/**/*.{rb,erb,yml,rake}").to_s] + [ root.join("db/seeds.rb").to_s ]
    files.reject! { |path| path == __FILE__ || !File.file?(path) || path.include?("/config/locales/") }
    offending = files.flat_map do |path|
      relative = Pathname(path).relative_path_from(root).to_s
      File.readlines(path).each_with_index.filter_map do |line, i|
        next unless line.match?(PATTERN)
        next if ALLOWED.any? { |file, text| file == relative && line.include?(text) }

        "#{relative}:#{i + 1}: #{line.strip}"
      end
    end
    expect(offending).to be_empty
  end

  it "keeps locale keys free of the removed names outside the guest page scope" do
    keys = Dir[Rails.root.join("config/locales/*.yml").to_s].flat_map { |f| File.readlines(f).grep(/seats_allowed|meal_preference|dietary_notes|event_invitations|Rsvp\b/) }
    expect(keys).to be_empty
  end

  it "cannot be rolled back" do
    require Rails.root.join("db/migrate/20261130100003_remove_per_event_rsvps.rb")
    expect { RemovePerEventRsvps.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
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
