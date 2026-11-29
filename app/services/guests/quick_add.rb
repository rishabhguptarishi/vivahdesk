module Guests
  # "Paste a list": groups separated by blank lines. Two or more lines make a
  # household (first line) with members (the rest); one line makes a household
  # named after its one member. Households start pending, the first member is
  # the main contact, and everyone is added by the organizer.
  class QuickAdd
    # A line that could not be saved (a name over 100 characters, say). Nothing
    # from the paste is kept when this is raised.
    class InvalidLine < StandardError
      attr_reader :line, :reason

      def initialize(line, reason)
        @line = line
        @reason = reason
        super("#{line}: #{reason}")
      end
    end

    def self.call(wedding, text, side:) = new(wedding, text, side).call

    def initialize(wedding, text, side)
      @wedding = wedding
      @text = text.to_s
      @side = Household::SIDES.include?(side.to_s) ? side.to_s : "both"
    end

    # Returns the number of households created.
    def call
      groups = parse
      return 0 if groups.empty?

      Household.transaction do
        groups.each do |name, guests|
          household = create_record(name) { @wedding.households.create!(name: name, side: @side) }
          guests.each { |guest| create_record(guest) { household.guests.create!(name: guest) } }
        end
      end
      groups.size
    end

    private

    def create_record(line)
      yield
    rescue ActiveRecord::RecordInvalid => e
      raise InvalidLine.new(line, e.record.errors.full_messages.to_sentence)
    end

    def parse
      @text.split(/(?:\r?\n[ \t]*){2,}/).filter_map do |block|
        lines = block.lines.map(&:strip).compact_blank
        next if lines.empty?

        lines.size == 1 ? [ lines.first, lines ] : [ lines.first, lines.drop(1) ]
      end
    end
  end
end
