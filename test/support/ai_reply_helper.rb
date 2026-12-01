# Running an AI feature's queued job in a system test (docs/design/ai.md, Traps: tests never call a provider). The real
# job, chat and RubyLLM run; only the provider's HTTP request is answered, from a saved reply (test/fixtures/files/ai/)
# streamed as Anthropic streams it. So a RubyLLM upgrade can only break these tests by changing what goes over the wire.
module AiReplyHelper
  include ActiveJob::TestHelper

  MESSAGES_URL = "https://api.anthropic.com/v1/messages".freeze

  private
    # Runs the queued jobs with moderation passing, answering the one provider request with the saved reply +name+, each
    # +replace+ key swapped for its value. +midway+ runs once the request has gone, before any of the reply arrives.
    # Returns the text the AI was asked: what's inside the request's marked block.
    def run_ai_job(name, midway: nil, replace: {})
      json = replace.reduce(file_fixture("ai/#{name}.json").read) do |text, (from, to)|
        assert_includes text, from, "#{name}.json has nothing to replace"
        text.sub(from) { to }
      end
      body = JSON.parse(json)
      requests = []
      stub_request(:post, MESSAGES_URL).to_return do |request|
        requests << JSON.parse(request.body)
        midway&.call
        { status: 200, headers: { "Content-Type" => "text/event-stream" }, body: event_stream(body) }
      end

      Ai::Moderation.stub(:flagged?, false) { perform_enqueued_jobs }

      assert_equal 1, requests.size, "the provider was asked #{requests.size} times"
      assert_equal true, requests.sole["stream"], "the request didn't ask for a stream"
      requests.sole["messages"].last["content"].sole["text"][/\A<(\w+)>\n(.*)\n<\/\1>\z/m, 2]
    end

    # The saved reply as Anthropic's server-sent events: each block opened, filled with its deltas (a citation arrives
    # before the text it supports) and closed. A search result block comes whole when it opens.
    def event_stream(body)
      events = [ { type: "message_start", message: body.except("content", "stop_reason").merge("content" => [], "stop_reason" => nil) } ]
      body["content"].each_with_index do |block, index|
        events.concat(block_events(block, index))
      end
      events << { type: "message_delta", delta: { stop_reason: body["stop_reason"] }, usage: body["usage"] }
      events << { type: "message_stop" }
      events.map { "event: #{it[:type]}\ndata: #{it.to_json}\n\n" }.join
    end

    def block_events(block, index)
      deltas = case block["type"]
      when "text"
        Array(block["citations"]).map { { type: "citations_delta", citation: it } } +
          block["text"].scan(/.{1,40}/m).map { { type: "text_delta", text: it } }
      when "server_tool_use"
        [ { type: "input_json_delta", partial_json: block["input"].to_json } ]
      else
        []
      end
      opened = case block["type"]
      when "text" then { type: "text", text: "" }
      when "server_tool_use" then block.merge("input" => {})
      else block
      end

      [ { type: "content_block_start", index:, content_block: opened },
        *deltas.map { { type: "content_block_delta", index:, delta: it } },
        { type: "content_block_stop", index: } ]
    end
end
