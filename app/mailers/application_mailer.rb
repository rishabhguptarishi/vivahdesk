class ApplicationMailer < ActionMailer::Base
  # Production must set MAIL_FROM to a sender the SMTP account may use; outside
  # production a placeholder keeps development and tests working.
  default from: ENV.fetch("MAIL_FROM") { "noreply@example.com" unless Rails.env.production? }
  layout "mailer"
end
