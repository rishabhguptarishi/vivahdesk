module Guests
  # Applies one household submission from the guest RSVP page: answers per
  # guest and event, meal choices, and named plus-ones up to the open seats.
  # Everything runs in one transaction behind a lock on the household, so
  # relatives submitting at once cannot exceed the seat cap or add duplicates.
  class SubmitRsvp
    ANSWERS = %w[attending declined].freeze

    Result = Struct.new(:ok, :errors, :closed, keyword_init: true) do
      def ok? = ok
      def closed? = closed
    end

    def self.call(**) = new(**).call

    def initialize(household:, answers:, new_guests:, source: :guest, actor: :guest_link, enforce_deadline: true)
      @household = household
      @answers = answers.to_h.transform_keys(&:to_s)
      @new_guests = Array(new_guests)
      @source = source
      @actor = actor
      @enforce_deadline = enforce_deadline
    end

    def call
      return Result.new(ok: false, errors: [], closed: true) if closed?

      errors = []
      @invalid = []
      Household.transaction do
        @household.lock!
        load_context
        errors.concat(add_new_guests)
        Rsvps::Sync.call(@household)
        apply_answers
        raise ActiveRecord::Rollback if @invalid.any?
      end
      return Result.new(ok: false, errors: @invalid.uniq, closed: false) if @invalid.any?

      Result.new(ok: true, errors:, closed: false)
    end

    private

    def closed? = @enforce_deadline && !@household.wedding.rsvp_open?

    # Guests answer invited events that are shown to them; organizers record
    # answers for every invited event, hidden ones included.
    def answerable_events
      @source.to_s == "organizer" ? @household.events : @household.events.where(visible_to_guests: true)
    end

    def load_context
      @guests = @household.guests.index_by { |guest| guest.id.to_s }
      @by_name = @guests.values.index_by { |guest| name_key(guest.name) }
      @events = answerable_events.index_by { |event| event.id.to_s }
    end

    # Creates plus-ones up to the open seats and folds their answers into
    # @answers. Returns error messages for anyone dropped over the limit.
    def add_new_guests
      seats = @household.open_seats
      dropped = 0
      @new_guests.each do |attrs|
        next unless attrs.is_a?(Hash)

        attrs = attrs.stringify_keys
        key = name_key(attrs["name"])
        next if key.blank?

        guest = @by_name[key]
        if guest.nil?
          if seats.zero?
            dropped += 1
            next
          end
          guest = create_guest(attrs)
          next if guest.nil?

          seats -= 1
        end
        merge_answers(guest, attrs)
      end
      dropped.zero? ? [] : [ I18n.t("guests.submit.seat_limit", count: dropped) ]
    end

    def create_guest(attrs)
      age = Guest::AGE_GROUPS.include?(attrs["age_group"]) ? attrs["age_group"] : "adult"
      guest = @household.guests.build(name: attrs["name"].to_s.strip, age_group: age)
      return invalid(guest) unless guest.save

      @guests[guest.id.to_s] = guest
      @by_name[name_key(guest.name)] = guest
    end

    def merge_answers(guest, attrs)
      mine = (@answers[guest.id.to_s] ||= {})
      mine["events"] = mine["events"].to_h.merge(attrs["events"].is_a?(Hash) ? attrs["events"] : {})
      # A blank plus-one row must not wipe what an existing guest already has.
      %w[meal_preference dietary_notes].each { |field| mine[field] = attrs[field] if attrs[field].present? }
    end

    def apply_answers
      @answers.each do |guest_id, answer|
        guest = @guests[guest_id]
        next if guest.nil? || !answer.is_a?(Hash)

        answer = answer.to_h.stringify_keys
        update_details(guest, answer)
        record_statuses(guest, answer["events"].is_a?(Hash) ? answer["events"] : {})
      end
    end

    def update_details(guest, answer)
      changes = {}
      if answer.key?("meal_preference")
        meal = answer["meal_preference"].to_s
        changes[:meal_preference] = meal.presence if meal.blank? || Guest::MEAL_PREFERENCES.include?(meal)
      end
      changes[:dietary_notes] = answer["dietary_notes"].to_s.strip.presence if answer.key?("dietary_notes")
      invalid(guest) if changes.any? && !guest.update(changes)
    end

    def record_statuses(guest, statuses)
      statuses.each do |event_id, status|
        event = @events[event_id.to_s]
        next if event.nil? || !ANSWERS.include?(status.to_s)

        Rsvps::Record.call(guest:, event:, status:, source: @source, actor: @actor)
      rescue Rsvps::NotInvited
        next
      end
    end

    # Collects a guest's validation errors; the whole submission rolls back.
    def invalid(guest)
      @invalid.concat(guest.errors.full_messages)
      nil
    end

    def name_key(name) = name.to_s.strip.downcase.presence
  end
end
