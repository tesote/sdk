require 'uri'

module TesoteSdk
  # What an error or a log line may say about a request: never a key or a body.
  #
  # @api private
  module Redaction
    private

    def build_request_summary(method, uri, body)
      {
        method: method,
        path: uri.path,
        query: redact_query(uri.query),
        body_shape: describe_body_shape(body)
      }
    end

    def redact_query(query_string)
      return nil if query_string.nil? || query_string.empty?

      URI.decode_www_form(query_string).to_h { |(k, v)| [k, redact_secret_value(k, v)] }
    end

    def redact_secret_value(key, value)
      return '[REDACTED]' if key.to_s.match?(/key|token|secret|password/i)

      value
    end

    def redact_headers(req)
      req.each_capitalized.to_h do |key, value|
        if key.casecmp('authorization').zero?
          [key, redact_bearer(value)]
        else
          [key, value]
        end
      end
    end

    def redact_bearer(value)
      return value unless value.is_a?(String) && value.start_with?('Bearer ')

      token = value.sub(/\ABearer\s+/, '')
      last4 = token[-4..] || ''
      "Bearer ****#{last4}"
    end

    def describe_body_shape(body)
      return nil if body.nil?
      return { type: 'string', bytes: body.bytesize } if body.is_a?(String)
      return { type: 'array', items: body.size } if body.is_a?(Array)
      return { type: 'hash', keys: body.keys.map(&:to_s) } if body.is_a?(Hash)

      { type: body.class.name }
    end
  end
end
