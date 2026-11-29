# Request specs for Ask: a real cache (the test default is a null store, which
# would rate-limit every question) and an enabled Ask.
RSpec.shared_context "with ask enabled" do
  around do |example|
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rails.cache = original
  end

  # The job is not run in request specs, so this client is never called.
  before { allow(Ask).to receive(:client).and_return(fake_client) }

  # The name the page subscribes to, verified the way Turbo's channel does.
  def signed_stream_names(html)
    Nokogiri::HTML(html).css("turbo-cable-stream-source").map { |el| el["signed-stream-name"] }
  end

  def verified_stream(signed) = Turbo.signed_stream_verifier.verified(signed)
end

RSpec.configure { |config| config.include_context "with ask enabled", :ask }
