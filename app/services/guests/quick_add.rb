module Guests
  # "Paste a list": groups separated by blank lines. Two or more lines make a
  # household (first line) with guests (the rest); one line makes a household
  # named after its one guest. Everyone is invited to every event.
  class QuickAdd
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

      events = @wedding.events.to_a
      Household.transaction do
        groups.each do |name, guests|
          household = @wedding.households.create!(name: name, side: @side, seats_allowed: guests.size)
          events.each { |event| household.event_invitations.create!(event: event) }
          guests.each { |guest| household.guests.create!(name: guest) }
        end
      end
      groups.size
    end

    private

    def parse
      @text.split(/(?:\r?\n[ \t]*){2,}/).filter_map do |block|
        lines = block.lines.map(&:strip).compact_blank
        next if lines.empty?

        lines.size == 1 ? [ lines.first, lines ] : [ lines.first, lines.drop(1) ]
      end
    end
  end
end
