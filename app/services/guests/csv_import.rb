require "csv"

module Guests
  # Parses a guest CSV into households (preview) and persists them (commit).
  # Parsing never touches the database except to read; commit re-parses, so the
  # data written is always the data just validated, all-or-nothing.
  class CsvImport
    COLUMNS = %w[household guest side phone age_group meal events].freeze
    REQUIRED = %w[household guest].freeze
    MAX_BYTES = 1.megabyte
    MAX_ROWS = 2000

    Error = Data.define(:line, :message)
    GuestRow = Data.define(:name, :age_group, :meal_preference)
    HouseholdRow = Data.define(:line, :name, :side, :phone, :events, :guests)
    Result = Data.define(:rows, :errors)

    # Header row plus one example, using the wedding's own event names.
    def self.template(wedding)
      CSV.generate do |csv|
        csv << COLUMNS
        csv << [ "Sharma family", "Raj Sharma", "bride", "+919876543210", "adult", "veg", wedding.events.map(&:name).join(";") ]
        csv << [ "Sharma family", "Sita Sharma", "", "", "child", "", "" ]
      end
    end

    # The decoded text, so a confirm form can carry it to #commit.
    attr_reader :text

    def initialize(wedding, io)
      @wedding = wedding
      @raw = io.respond_to?(:read) ? io.read(MAX_BYTES + 1).to_s : io.to_s
      @text = decode(@raw)
    end

    def preview = @preview ||= parse

    def commit
      result = preview
      return 0 if result.errors.any?

      Household.transaction { result.rows.each { |row| create_household(row) } }
      result.rows.size
    end

    private

    def decode(raw)
      bytes = raw.b.delete_prefix("\xEF\xBB\xBF".b)
      utf8 = bytes.dup.force_encoding(Encoding::UTF_8)
      return utf8 if utf8.valid_encoding?

      bytes.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
    end

    def parse
      return failure(1, :too_large) if @raw.bytesize > MAX_BYTES

      @errors = []
      @groups = {}
      @existing = @wedding.households.kept.pluck(:name).to_set { |name| name.strip.downcase }
      @events = @wedding.events.to_a
      read_rows
      Result.new(rows: @errors.empty? ? @groups.values : [], errors: @errors.sort_by(&:line))
    rescue CSV::MalformedCSVError => e
      failure(e.line_number || 1, :malformed, detail: e.message)
    end

    def read_rows
      csv = CSV.new(@text, headers: true, skip_blanks: true,
                    header_converters: ->(header) { header.to_s.strip.downcase })
      count = 0
      csv.each do |row|
        if (count += 1) > MAX_ROWS
          @errors << error(csv.lineno, :too_many_rows, max: MAX_ROWS)
          break
        end
        absorb(row, csv.lineno)
      end
      missing = REQUIRED - (csv.headers.is_a?(Array) ? csv.headers : [])
      @errors = [ error(1, :missing_columns, columns: missing.join(", ")) ] if missing.any?
    end

    def absorb(row, line)
      household = cell(row, "household")
      guest = cell(row, "guest")
      return @errors << error(line, :household_blank) if household.blank?
      return @errors << error(line, :guest_blank) if guest.blank?

      side = choice(row, "side", Household::SIDES, line, :unknown_side) || "both"
      age = choice(row, "age_group", Guest::AGE_GROUPS, line, :unknown_age_group) || "adult"
      meal = choice(row, "meal", Guest::MEAL_PREFERENCES, line, :unknown_meal)
      events = events_for(cell(row, "events"), line)

      key = household.downcase
      if (group = @groups[key])
        @groups[key] = group.with(guests: group.guests + [ GuestRow.new(guest, age, meal) ])
      else
        @errors << error(line, :household_exists, name: household) if @existing.include?(key)
        @groups[key] = HouseholdRow.new(line, household, side, cell(row, "phone").presence, events, [ GuestRow.new(guest, age, meal) ])
      end
    end

    # Stripped cell text; undoes the leading quote the export adds to formulas.
    def cell(row, name)
      row[name].to_s.strip.sub(/\A'(?=[=+\-@\t\r])/, "")
    end

    def choice(row, name, allowed, line, key)
      value = cell(row, name)
      return if value.blank?

      normal = value.downcase.tr(" -", "__")
      return normal if allowed.include?(normal)

      @errors << error(line, key, value: value)
      nil
    end

    def events_for(value, line)
      return @events if value.blank?

      value.split(";").map(&:strip).compact_blank.filter_map do |name|
        @events.find { |event| event.name.strip.casecmp?(name) } || begin
          @errors << error(line, :unknown_event, name: name)
          nil
        end
      end.uniq
    end

    def create_household(row)
      household = @wedding.households.create!(name: row.name, side: row.side, phone: row.phone, seats_allowed: row.guests.size)
      row.events.each { |event| household.event_invitations.create!(event: event) }
      row.guests.each do |guest|
        household.guests.create!(name: guest.name, age_group: guest.age_group, meal_preference: guest.meal_preference)
      end
    end

    def failure(line, key, **options)
      Result.new(rows: [], errors: [ error(line, key, **options) ])
    end

    def error(line, key, **options)
      Error.new(line, I18n.t("guests.import.errors.#{key}", **options))
    end
  end
end
