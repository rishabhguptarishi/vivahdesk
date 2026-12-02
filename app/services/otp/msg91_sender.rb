require "net/http"

module Otp
  # Sends codes through MSG91: SMS by the Flow API, WhatsApp by an approved
  # authentication template. The message wording lives in the DLT and WhatsApp
  # templates; only variables are sent. The DLT sender header is attached to the
  # SMS template in MSG91, so it is not sent. A WhatsApp authentication template
  # has fixed wording set by Meta: its one body variable is the code, and its
  # copy-code button takes the code too. Neither the code nor the full number is
  # ever logged.
  class Msg91Sender < Sender
    SMS_URL = "https://control.msg91.com/api/v5/flow".freeze
    WHATSAPP_URL = "https://api.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/".freeze

    def initialize(env: ENV, transport: nil)
      @env = env
      @transport = transport || method(:post)
    end

    def channels
      list = []
      list << :whatsapp if configured?("MSG91_AUTH_KEY", "MSG91_WHATSAPP_NUMBER", "MSG91_WHATSAPP_TEMPLATE")
      list << :sms if configured?("MSG91_AUTH_KEY", "MSG91_SMS_TEMPLATE_ID")
      list
    end

    def deliver(phone:, code:, channel:, wedding_title:, locale:)
      raise DeliveryError, "channel #{channel} is not configured" unless channels.include?(channel.to_sym)

      digits = phone.to_s.delete("^0-9")
      uri, body = channel.to_sym == :sms ? sms_request(digits, code, wedding_title) : whatsapp_request(digits, code, locale)
      status, response = @transport.call(URI(uri), body.to_json, { "authkey" => @env["MSG91_AUTH_KEY"], "Content-Type" => "application/json", "Accept" => "application/json" })
      raise DeliveryError, "MSG91 #{channel} failed (status #{status})" unless status.to_i.between?(200, 299) && !error_body?(response)

      true
    rescue DeliveryError
      raise
    rescue StandardError => e
      raise DeliveryError, "MSG91 #{channel} failed (#{e.class})"
    end

    private

    def configured?(*keys)
      keys.all? { |k| @env[k].present? }
    end

    def sms_request(digits, code, wedding_title)
      [ SMS_URL, { template_id: @env["MSG91_SMS_TEMPLATE_ID"], short_url: "0",
                   recipients: [ { mobiles: digits, code:, wedding: wedding_title } ] } ]
    end

    def whatsapp_request(digits, code, locale)
      [ WHATSAPP_URL, {
        integrated_number: @env["MSG91_WHATSAPP_NUMBER"], content_type: "template",
        payload: { messaging_product: "whatsapp", type: "template", template: {
          name: @env["MSG91_WHATSAPP_TEMPLATE"],
          language: { code: locale.to_s == "hi" ? "hi" : "en", policy: "deterministic" },
          to_and_components: [ { to: [ digits ], components: {
            body_1: { type: "text", value: code }, button_1: { subtype: "url", type: "text", value: code }
          } } ]
        } }
      } ]
    end

    def error_body?(response)
      JSON.parse(response.to_s)["type"] == "error"
    rescue JSON::ParserError
      false
    end

    def post(uri, json_body, headers)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 5
      response = http.post(uri.request_uri, json_body, headers)
      [ response.code.to_i, response.body.to_s ]
    end
  end
end
