# A stand-in for Anthropic::Client: hands back scripted responses and records
# every request. Responses are real SDK Message objects, so the engine sees the
# same block types it does in production. The real API is never called.
module AskFakes
  USAGE = { input_tokens: 10, output_tokens: 5, cache_creation: nil, cache_creation_input_tokens: nil,
            cache_read_input_tokens: nil, inference_geo: nil, server_tool_use: nil, service_tier: nil,
            output_tokens_details: nil, speed: nil }.freeze

  class Client
    attr_reader :requests

    def initialize(*responses)
      @responses = responses
      @requests = []
    end

    def messages = self

    def create(**params)
      @requests << params.merge(messages: params[:messages].dup)
      @responses.shift or raise "FakeClient: no scripted response left"
    end
  end

  def fake_message(stop_reason, content, usage: USAGE)
    Anthropic::Models::Message.new(id: "msg_#{SecureRandom.hex(4)}", type: :message, role: :assistant,
                                   model: :"claude-opus-5-5", content: content, stop_reason: stop_reason,
                                   stop_sequence: nil, usage: usage, stop_details: nil)
  end

  def text_block(text) = { type: :text, text: text, citations: nil }

  def tool_use_block(name, input = {}, id: "toolu_#{SecureRandom.hex(4)}")
    { type: :tool_use, id: id, name: name, input: input, caller: { type: :direct } }
  end

  def final_message(text) = fake_message(:end_turn, [ text_block(text) ])

  def tool_message(*blocks) = fake_message(:tool_use, blocks)

  def fake_client(*responses) = Client.new(*responses)
end

RSpec.configure { |config| config.include AskFakes }
