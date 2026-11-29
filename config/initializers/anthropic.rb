# Claude client for Ask. Without ANTHROPIC_API_KEY there is no client and Ask
# stays off (the button is hidden).
if ENV["ANTHROPIC_API_KEY"].present?
  Rails.application.config.x.anthropic_client = Anthropic::Client.new(api_key: ENV["ANTHROPIC_API_KEY"], timeout: 60.0)
end
