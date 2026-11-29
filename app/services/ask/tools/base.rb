module Ask
  module Tools
    # Raised for anything the model got wrong (bad input, unknown tool, not
    # found). The engine returns the message to the model as an is_error result.
    class Error < StandardError; end

    # A tool set: a registry of read-only tools, each with a declared input
    # schema. The registry is the only dispatch path, so a name that isn't in it
    # can never reach a method. Subclasses scope every query to their own
    # wedding (or household) themselves.
    class Base
      ROW_CAP = 50
      Param = Data.define(:type, :description, :required, :min, :max)
      Tool = Data.define(:description, :params)

      class_attribute :registry, default: {}, instance_writer: false

      # tool "name", "what it does", param: Param, ...; implemented by #run_<name>.
      def self.tool(name, description, params = {})
        self.registry = registry.merge(name => Tool.new(description:, params:))
      end

      def self.param(type, description, required: false, min: nil, max: nil)
        Param.new(type:, description:, required:, min:, max:)
      end

      # Tool definitions for the Messages API: strict, closed schemas.
      def definitions
        registry.map do |name, tool|
          schema = { type: "object", properties: tool.params.transform_values { |p| property(p) }, additionalProperties: false }
          required = tool.params.select { |_, p| p.required }.keys.map(&:to_s)
          schema[:required] = required if required.any?
          { name: name, description: tool.description, strict: true, input_schema: schema }
        end
      end

      # Validates the model's input against the tool's schema and runs it.
      # Returns a JSON-able Hash, or raises Ask::Tools::Error.
      def call(name, input)
        tool = registry[name.to_s] or raise Error, "unknown tool: #{name}"
        send("run_#{name}", **validate(tool, input))
      end

      private

      def property(param)
        type = param.type == :integer ? "integer" : "string"
        description = param.type == :date ? "#{param.description} (YYYY-MM-DD)" : param.description
        { type: type, description: description }
      end

      def validate(tool, input)
        raise Error, "input must be an object" unless input.respond_to?(:to_h) && !input.is_a?(Array)

        input = input.to_h.deep_stringify_keys
        names = tool.params.keys.map(&:to_s)
        extra = input.keys - names
        raise Error, "unexpected field(s): #{extra.join(', ')}" if extra.any?

        tool.params.each_with_object({}) do |(name, param), args|
          value = input[name.to_s]
          if value.nil?
            raise Error, "#{name} is required" if param.required

            next
          end
          args[name] = cast(name, param, value)
        end
      end

      def cast(name, param, value)
        case param.type
        when :string then cast_string(name, param, value)
        when :integer then cast_integer(name, param, value)
        when :date then cast_date(name, value)
        end
      end

      def cast_string(name, param, value)
        raise Error, "#{name} must be a string" unless value.is_a?(String)

        text = value.strip
        raise Error, "#{name} must not be empty" if text.empty?
        raise Error, "#{name} must be at most #{param.max} characters" if param.max && text.length > param.max

        text
      end

      def cast_integer(name, param, value)
        raise Error, "#{name} must be an integer" unless value.is_a?(Integer)
        raise Error, "#{name} must be between #{param.min} and #{param.max}" if (param.min && value < param.min) || (param.max && value > param.max)

        value
      end

      def cast_date(name, value)
        raise Error, "#{name} must be a string date like 2027-02-10" unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        Date.strptime(value, "%Y-%m-%d")
      rescue Date::Error
        raise Error, "#{name} must be a real date like 2027-02-10"
      end

      # --- shared output shapes (compact: ISO dates, wedding-zone times) ---

      def local_time(time, zone) = time&.in_time_zone(zone)&.iso8601

      def clock(time) = time&.strftime("%H:%M")

      def member_json(guest)
        { name: guest.name, relation: guest.relation.presence, age_group: guest.age_group, phone: guest.phone.presence,
          main_contact: guest.main_contact }
      end

      # One entry per plan; "family" is the household plan.
      def travel_json(household)
        names = household.guests.index_by(&:id)
        household.travel_plans.sort_by(&:id).map do |plan|
          { for: plan.guest_id ? names[plan.guest_id]&.name : "family",
            arrival_on: plan.arrival_on&.iso8601, arrival_time: clock(plan.arrival_time),
            departure_on: plan.departure_on&.iso8601, departure_time: clock(plan.departure_time),
            transport_mode: plan.transport_mode, transport_number: plan.transport_number.presence,
            station: plan.station.presence, needs_parking: plan.needs_parking }
        end
      end

      def event_json(event, zone, organizer:)
        json = { name: event.name, starts_at: local_time(event.starts_at, zone), ends_at: local_time(event.ends_at, zone),
                 venue: event.venue_name.presence, address: event.address.presence, dress_code: event.dress_code.presence,
                 menu: event.menu_items.map { |item| { course: item.course, name: item.name, diet: item.diet } } }
        organizer ? json.merge(id: event.id, visible_to_guests: event.visible_to_guests) : json
      end

      def capped(rows)
        { rows: rows.first(ROW_CAP), total: rows.size, truncated: rows.size > ROW_CAP }
      end
    end
  end
end
