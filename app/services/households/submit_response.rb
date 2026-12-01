module Households
  # Applies one submission of the family's answer: coming or not, the members
  # who are coming, the family's travel (plus members travelling separately),
  # a dietary note and the WhatsApp choice. It serves the guest session and the
  # organizer's phone-call entry; the two differ only in what they may remove
  # and whether the deadline applies.
  #
  # Everything runs in one transaction behind a lock on the household, so two
  # relatives submitting at once cannot add the same person twice. Nothing is
  # deleted automatically when declining; explicit removals follow the usual
  # rules. Edits to existing members still apply then, new people and travel do not.
  class SubmitResponse
    ANSWERS = %w[attending declined].freeze
    TRAVEL_FIELDS = %w[arrival_on arrival_time departure_on departure_time transport_mode transport_number station needs_parking].freeze
    MEMBER_FIELDS = %w[name age_group relation phone].freeze

    Result = Struct.new(:ok, :errors, :closed, keyword_init: true) do
      def ok? = ok
      def closed? = closed
    end

    def self.call(**) = new(**).call

    def initialize(household:, params:, source: :guest, actor: :guest_link, enforce_deadline: true)
      @household = household
      @params = params.to_h.deep_stringify_keys
      @source = source.to_sym
      @label = RsvpChange.actor_label(actor)
      @enforce_deadline = enforce_deadline
    end

    def call
      return Result.new(ok: false, errors: [], closed: true) if closed?

      @errors = []
      @travel_changed = false
      Household.transaction do
        @household.lock!
        load_members
        apply
        raise ActiveRecord::Rollback if @errors.any?
      end
      Result.new(ok: @errors.empty?, errors: @errors.uniq, closed: false)
    end

    private

    def organizer? = @source == :organizer

    def closed? = @enforce_deadline && !@household.wedding.rsvp_open?

    def apply
      response = resolve_response
      update_household(response)
      move_main_contact
      return members.each { |attrs| apply_member(attrs, edits_only: true) } if response == "declined"

      apply_family_travel(response)
      members.each { |attrs| apply_member(attrs) }
      log(:travel_changed) if @travel_changed
    end

    # The submitted answer, or the saved one when none is submitted. A guest
    # must have answered one way or the other.
    def resolve_response
      given = @params["response"].to_s
      response = ANSWERS.include?(given) ? given : @household.response
      @errors << I18n.t("households.submit_response.errors.response_required") if response == "pending" && !organizer?
      response
    end

    def update_household(response)
      changes = { response: }
      changes[:responded_at] = Time.current if response != @household.response
      changes[:dietary_note] = @params["dietary_note"].to_s.strip.presence if @params.key?("dietary_note")
      if @params.key?("whatsapp_reminders")
        changes[:whatsapp_reminders] = ActiveModel::Type::Boolean.new.cast(@params["whatsapp_reminders"]) || false
      end
      old = @household.response
      if @household.update(changes)
        log(:response, old_value: old, new_value: response) if old != response
      else
        @errors.concat(@household.errors.full_messages)
      end
    end

    # Organizers may hand the main-contact flag to another member. The old flag
    # is cleared first, so the one-per-household index never sees two.
    def move_main_contact
      target = @members_by_id[@params["main_contact_id"].to_s]
      return unless organizer? && target && !target.main_contact?

      Guest.where(household_id: @household.id, main_contact: true).update_all(main_contact: false)
      @members_by_id.each_value do |guest|
        guest.main_contact = false
        guest.clear_attribute_changes(%w[main_contact])
      end
      target.update!(main_contact: true)
    end

    def apply_family_travel(response)
      attrs = travel_attrs(@params["travel"])
      plan = @household.family_travel_plan || @household.build_family_travel_plan
      save_plan(plan, attrs, label: nil) if plan.persisted? || attrs.except("needs_parking").values.any?(&:present?) || attrs["needs_parking"]
      return unless response == "attending" && plan.arrival_on.nil?

      @errors << I18n.t("households.submit_response.errors.arrival_required")
    end

    def travel_attrs(raw)
      return {} unless raw.is_a?(Hash)

      attrs = raw.stringify_keys.slice(*TRAVEL_FIELDS).transform_values { |value| value.is_a?(String) ? value.strip.presence : value }
      attrs["needs_parking"] = truthy?(attrs["needs_parking"]) if attrs.key?("needs_parking")
      attrs
    end

    def save_plan(plan, attrs, label:)
      plan.assign_attributes(attrs)
      return unless plan.new_record? || plan.changed?

      if plan.save
        @travel_changed = true
      else
        @errors.concat(prefixed(plan.errors.full_messages, label))
      end
    end

    def members
      raw = @params["members"]
      raw = raw.values if raw.is_a?(Hash)
      Array(raw).grep(Hash).map(&:stringify_keys)
    end

    def load_members
      guests = @household.guests.includes(:travel_plan).order(:id).to_a
      @members_by_id = guests.index_by { |guest| guest.id.to_s }
      @members_by_name = guests.index_by { |guest| name_key(guest.name) }
    end

    def apply_member(attrs, edits_only: false)
      guest =
        if attrs["id"].present?
          existing = @members_by_id[attrs["id"].to_s]
          return if existing.nil? # not in this household
          return remove_member(existing) if truthy?(attrs["_destroy"])

          update_member(existing, attrs)
          existing
        elsif !edits_only && name_key(attrs["name"]) && !@members_by_name.key?(name_key(attrs["name"]))
          create_member(attrs)
        end
      apply_member_travel(guest, attrs) if !edits_only && guest&.persisted?
    end

    def create_member(attrs)
      guest = @household.guests.build(member_attrs(attrs).reverse_merge("age_group" => "adult"))
      guest.added_by_guest = !organizer?
      guest.reviewed_at = Time.current if organizer?
      return invalid(guest) unless guest.save

      @members_by_id[guest.id.to_s] = guest
      @members_by_name[name_key(guest.name)] = guest
      log(:member_added, new_value: guest.name)
      guest
    end

    def update_member(guest, attrs)
      changes = member_attrs(attrs)
      if changes.key?("name") && (other = @members_by_name[name_key(changes["name"])]) && other != guest
        @errors << I18n.t("households.submit_response.errors.duplicate_name", name: changes["name"])
        return
      end
      old_key = name_key(guest.name)
      return invalid(guest) unless guest.update(changes)

      # A renamed member frees the old name for someone new.
      @members_by_name.delete(old_key) if @members_by_name[old_key] == guest
      @members_by_name[name_key(guest.name)] = guest
    end

    # Guests may only remove people they added, never the main contact, and
    # never a member who holds a login number (that goes through Login numbers,
    # which keeps its rules and history); organizers may remove anyone but the
    # main contact. Anything else a
    # crafted request asks for is ignored.
    def remove_member(guest)
      return if guest.main_contact?
      return unless organizer? || guest.added_by_guest?

      if !organizer? && guest.phone.present?
        @errors << I18n.t("households.submit_response.errors.remove_number_first", name: guest.name)
        return
      end

      guest.destroy!
      @members_by_id.delete(guest.id.to_s)
      @members_by_name.delete(name_key(guest.name))
      log(:member_removed, old_value: guest.name)
    end

    # Ticked: the member has their own plan. Unticked: it is deleted. Not
    # submitted: left as it is.
    def apply_member_travel(guest, attrs)
      flag = attrs["travels_separately"]
      return if flag.blank?

      plan = guest.travel_plan
      if truthy?(flag)
        plan ||= TravelPlan.new(household: @household, guest:)
        save_plan(plan, travel_attrs(attrs["travel"]), label: guest.name)
      elsif plan
        plan.destroy!
        @travel_changed = true
      end
    end

    def member_attrs(attrs)
      allowed = organizer? ? MEMBER_FIELDS : MEMBER_FIELDS - %w[phone] # guests change numbers only through Login numbers
      attrs.slice(*allowed).transform_values { |value| value.is_a?(String) ? value.squish : value }
    end

    def invalid(guest)
      @errors.concat(prefixed(guest.errors.full_messages, guest.name.presence))
      nil
    end

    def prefixed(messages, label) = label ? messages.map { |message| "#{label}: #{message}" } : messages

    def log(kind, old_value: nil, new_value: nil)
      RsvpChange.create!(wedding_id: @household.wedding_id, household_id: @household.id, kind: kind.to_s,
                         actor_label: @label, old_value:, new_value:)
    end

    def truthy?(value) = ActiveModel::Type::Boolean.new.cast(value) || false

    def name_key(name) = name.to_s.squish.downcase.presence
  end
end
