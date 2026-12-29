require 'spec_helper'

# Answers requests in order and keeps them, so a spec can read what was sent.
module ApiStub
  Sent = Struct.new(:verb, :uri, :body, :headers) do
    def query
      URI.decode_www_form(uri.query.to_s).to_h
    end

    def json
      JSON.parse(body)
    end
  end

  def sent
    @sent ||= []
  end

  # Each answer is a body (sent with 200) or [status, body].
  def answer_with(*answers)
    queue = answers.map { |a| a.is_a?(Array) ? a : [200, a] }
    stub_request(:any, /example\.test/).to_return do |request|
      sent << Sent.new(request.method, URI(request.uri.to_s), request.body, request.headers)
      status, body = queue.shift
      { status: status, body: body.is_a?(String) ? body : body.to_json }
    end
  end

  def client(klass = TesoteSdk::V2::Client, **options)
    klass.new(api_key: 'sk_test', base_url: 'https://api.example.test', base_delay: 0.0, max_delay: 0.0, **options)
  end
end

RSpec.configure { |config| config.include ApiStub }
