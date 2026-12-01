require "csv"

module Guests
  # Parses a guest CSV into households (preview) and persists them (commit).
  # Parsing never touches the database except to read; commit re-parses, so the
  # data written is always the data just validated, all-or-nothing.
  class CsvImport
    COLUMNS = %w[household guest relation side phone age_group].freeze
    REQUIRED = %w[household guest].freeze
    MAX_BYTES = 1.megabyte
    MAX_ROWS = 2000
    MAX_NAME = 100
    MAX_RELATION = 50

    Error = Data.define(:line, :message)
    GuestRow = Data.define(:name, :age_group, :relation)
    HouseholdRow = Data.define(:line, :name, :side, :phone, :login_phone, :guests)
    Result = Data.define(:rows, :errors, :warnings)

    # Header row plus one example family. Columns it does not list (the old
    # events and meal ones, say) are ignored on import.
    def self.template
      CSV.generate do |csv|
        csv << COLUMNS
        csv << [ "Sharma family", "Raj Sharma", "Father", "bride", "+919876543210", "adult" ]
        csv << [ "Sharma family", "Sita Sharma", "Mother", "", "", "adult" ]
        csv << [ "Sharma family", "Aarav Sharma", "Son", "", "", "child" ]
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
      @warnings = []
      @groups = {}
      @existing = @wedding.households.kept.pluck(:name).to_set { |name| name.strip.downcase }
      read_rows
      rows = @errors.empty? ? finish_rows : []
      Result.new(rows:, errors: @errors.sort_by(&:line), warnings: @errors.empty? ? @warnings.sort_by(&:line) : [])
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

    # Defaults the side and decides whether the family phone can also be a
    # login number: it can't if a kept member in this wedding or an earlier
    # household in the file already has it.
    def finish_rows
      taken = Guest.joins(:household).merge(Household.kept).where(households: { wedding_id: @wedding.id })
                   .where.not(phone: nil).pluck(:phone).to_set
      @groups.values.map do |row|
        login = row.phone
        if login && !taken.add?(login)
          @warnings << warning(row.line, :duplicate_phone, line: row.line, phone: login)
          login = nil
        end
        row.with(side: row.side || "both", login_phone: login)
      end
    end

    def absorb(row, line)
      household = cell(row, "household")
      guest = cell(row, "guest")
      return @errors << error(line, :household_blank) if household.blank?
      return @errors << error(line, :guest_blank) if guest.blank?

      side = choice(row, "side", Household::SIDES, line, :unknown_side)
      age = choice(row, "age_group", Guest::AGE_GROUPS, line, :unknown_age_group) || "adult"
      relation = cell(row, "relation").presence
      phone = phone_for(cell(row, "phone"), line)
      @errors << error(line, :guest_too_long, max: MAX_NAME) if guest.length > MAX_NAME
      @errors << error(line, :relation_too_long, max: MAX_RELATION) if relation && relation.length > MAX_RELATION
      guest_row = GuestRow.new(guest, age, relation)

      key = household.downcase
      if (group = @groups[key])
        @groups[key] = merge(group, line, side:, phone:, guest_row:)
      else
        @errors << error(line, :household_exists, name: household) if @existing.include?(key)
        @groups[key] = HouseholdRow.new(line, household, side, phone, nil, [ guest_row ])
      end
    end

    # Later rows may add a missing side or phone and may repeat the household's
    # values; a different non-blank value is an error rather than silently dropped.
    def merge(group, line, side:, phone:, guest_row:)
      @errors << error(line, :conflicting_side, value: side) if side && group.side && side != group.side
      if phone && group.phone && phone != group.phone
        @errors << error(line, :conflicting_phone, value: phone)
      end
      group.with(side: group.side || side, phone: group.phone || phone, guests: group.guests + [ guest_row ])
    end

    # Stripped cell text; undoes the leading quote the export adds to formulas.
    def cell(row, name)
      row[name].to_s.strip.sub(/\A'(?=[=+\-@\t\r])/, "")
    end

    # E.164 for a valid number, nil for a blank cell or an invalid one (which is
    # reported as a line error).
    def phone_for(value, line)
      return if value.blank?

      PhoneNumber.normalize(value) || begin
        @errors << error(line, :invalid_phone, value: value)
        nil
      end
    end

    def choice(row, name, allowed, line, key)
      value = cell(row, name)
      return if value.blank?

      normal = value.downcase.tr(" -", "__")
      return normal if allowed.include?(normal)

      @errors << error(line, key, value: value)
      nil
    end

    # Households start pending; the first row's member becomes the main contact
    # (the first member created claims it) and every member is organizer-added.
    # The family phone goes on the household and on that main contact.
    def create_household(row)
      household = @wedding.households.create!(name: row.name, side: row.side, phone: row.phone)
      row.guests.each_with_index do |guest, index|
        household.guests.create!(name: guest.name, age_group: guest.age_group, relation: guest.relation,
                                 phone: index.zero? ? row.login_phone : nil)
      end
    end

    def failure(line, key, **options)
      Result.new(rows: [], errors: [ error(line, key, **options) ], warnings: [])
    end

    def warning(line, key, **options)
      Error.new(line, I18n.t("guests.import.warnings.#{key}", **options))
    end

    def error(line, key, **options)
      Error.new(line, I18n.t("guests.import.errors.#{key}", **options))
    end
  end
end
