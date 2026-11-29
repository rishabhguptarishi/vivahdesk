module Whatsapp
  # Interface for a WhatsApp Business provider. A real driver implements
  # #send_template and is chosen with config.x.whatsapp_provider.
  class Provider
    # to: E.164 phone, template: approved template name, params: ordered values
    # for the template, locale: "en" or "hi".
    def send_template(to:, template:, params:, locale:)
      raise NotImplementedError, "#{self.class} must implement #send_template"
    end
  end
end
