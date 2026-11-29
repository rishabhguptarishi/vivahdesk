module RequestHelpers
  def sign_in(user)
    post session_path, params: { email: user.email }
    code = ActionMailer::Base.deliveries.last.text_part.body.to_s[/\b\d{6}\b/]
    post session_path, params: { email: user.email, code: code }
  end
end

RSpec.configure { |config| config.include RequestHelpers, type: :request }
