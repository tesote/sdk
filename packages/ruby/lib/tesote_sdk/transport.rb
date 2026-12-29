require 'digest'
require 'json'
require 'net/http'
require 'openssl'
require 'securerandom'
require 'uri'

require_relative 'answers'
require_relative 'errors'
require_relative 'redaction'
require_relative 'version'

module TesoteSdk
  RateLimitInfo = Struct.new(:limit, :remaining, :reset, keyword_init: true)

  # Minimal LRU + TTL cache. Duck-typed: any object responding to #read(key)
  # and #write(key, value, ttl:) can be passed via :cache_backend.
  class CacheBackend
    Entry = Struct.new(:value, :expires_at)

    def initialize(max_size: 256)
      @max_size = max_size
      @data = {}
      @mutex = Mutex.new
    end

    def read(key)
      @mutex.synchronize do
        entry = @data.delete(key)
        return nil if entry.nil?
        if entry.expires_at < monotonic_now
          return nil
        end

        @data[key] = entry
        entry.value
      end
    end

    def write(key, value, ttl:)
      @mutex.synchronize do
        @data.delete(key)
        @data[key] = Entry.new(value, monotonic_now + ttl)
        @data.shift while @data.size > @max_size
        value
      end
    end

    def clear
      @mutex.synchronize { @data.clear }
    end

    private

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  class Transport
    include Redaction

    DEFAULT_BASE_URL = 'https://equipo.tesote.com/api'.freeze
    DEFAULT_OPEN_TIMEOUT = 5
    DEFAULT_READ_TIMEOUT = 30
    DEFAULT_MAX_ATTEMPTS = 3
    DEFAULT_BASE_DELAY = 0.250
    DEFAULT_MAX_DELAY = 8.0
    MUTATING_METHODS = %w[POST PUT PATCH DELETE].freeze
    RETRYABLE_STATUSES = [429, 502, 503, 504].freeze
    # Neither clears within a backoff: a query too heavy for the server, and the per-account
    # sync limit.
    NEVER_RETRIED_CODES = %w[QUERY_TIMEOUT SYNC_RATE_LIMIT_EXCEEDED].freeze
    # The longest wait, in seconds, that the API may ask for and the client sits out: a window of
    # its rate limit. After a longer one the error is raised at once, with retry_after.
    MAX_RETRY_AFTER = 60

    attr_reader :api_key, :base_url, :version_segment, :user_agent,
                :open_timeout, :read_timeout, :max_attempts, :base_delay,
                :max_delay, :logger, :cache_backend

    attr_accessor :last_rate_limit, :last_request_id

    def initialize(api_key:,
                   version_segment:,
                   base_url: DEFAULT_BASE_URL,
                   user_agent: nil,
                   open_timeout: DEFAULT_OPEN_TIMEOUT,
                   read_timeout: DEFAULT_READ_TIMEOUT,
                   max_attempts: DEFAULT_MAX_ATTEMPTS,
                   base_delay: DEFAULT_BASE_DELAY,
                   max_delay: DEFAULT_MAX_DELAY,
                   logger: nil,
                   cache_backend: nil,
                   sleeper: nil,
                   randomizer: nil)
      raise ConfigError, 'api_key is required' if api_key.nil? || api_key.to_s.empty?
      raise ConfigError, 'version_segment is required' if version_segment.nil? || version_segment.to_s.empty?
      raise ConfigError, 'max_attempts must be 1 or more' if max_attempts.to_i < 1

      @api_key = api_key.to_s.dup.freeze
      @version_segment = version_segment.to_s
      @base_url = base_url.to_s.sub(%r{/+\z}, '')
      @user_agent = user_agent || default_user_agent
      @open_timeout = open_timeout
      @read_timeout = read_timeout
      @max_attempts = max_attempts
      @base_delay = base_delay
      @max_delay = max_delay
      @logger = logger
      @cache_backend = cache_backend
      @sleeper = sleeper || ->(seconds) { sleep(seconds) }
      @randomizer = randomizer || ->(max) { Kernel.rand(max) }
      @last_rate_limit = nil
      @last_request_id = nil
    end

    # opts:
    #   :idempotency_key      → sent as Idempotency-Key, for tracing (auto-gen for mutations).
    #                           The API does not deduplicate by it.
    #   :retry_safe           → true when sending the request twice changes nothing on the
    #                           server. Only such a request is sent again after a timeout, a
    #                           lost connection, 502, 503 or 504. Default: true for a GET,
    #                           false for a mutation.
    #   :cache                → false to bypass; { ttl: int } to enable TTL cache
    #   :extra_headers        → hash of headers; one replaces the SDK's of the same name
    #   :required_keys        → keys the answer must have, and not as nil. An answer without
    #                           one raises a TransportError and is not cached. 'results[]' is
    #                           a list of objects, 'account{}' an object, 'per_page#' a number
    #                           of 1 or more, and 'results[].account_id' the key account_id of
    #                           every entry of results.
    def request(method, path, query: nil, body: nil, opts: {})
      method_upper = method.to_s.upcase
      uri = build_uri(path, query)
      execute_request(method_upper, uri, body, opts)
    end

    # why: GET /status and GET /whoami live at the API root, not under
    # /v1 or /v2 — bypass the version_segment but reuse all cross-cutting.
    def request_unversioned(method, path, query: nil, body: nil, opts: {})
      method_upper = method.to_s.upcase
      uri = build_unversioned_uri(path, query)
      execute_request(method_upper, uri, body, opts)
    end

    # Returns a RawResponse with body string + headers — used for file-download
    # endpoints (CSV/JSON export) where the SDK should not parse the body.
    RawResponse = Struct.new(:status, :body, :content_type, :content_disposition, :request_id, keyword_init: true)

    def request_raw(method, path, query: nil, body: nil, opts: {})
      execute_raw(method.to_s.upcase, build_uri(path, query), body, opts)
    end

    # request_raw with the whole path given, version included.
    def request_raw_unversioned(method, path, query: nil, body: nil, opts: {})
      execute_raw(method.to_s.upcase, build_unversioned_uri(path, query), body, opts)
    end

    private

    def execute_raw(method_upper, uri, body, opts)
      request_summary = build_request_summary(method_upper, uri, body)
      response, body_str, attempts = perform_with_retries(method_upper, uri, body, opts, request_summary)

      record_rate_limit(response)
      @last_request_id = response['x-request-id'] || response['X-Request-Id']
      status = response.code.to_i

      if status >= 200 && status < 300
        return RawResponse.new(
          status: status,
          body: body_str,
          content_type: response['content-type'] || response['Content-Type'],
          content_disposition: response['content-disposition'] || response['Content-Disposition'],
          request_id: @last_request_id
        )
      end

      raise ApiError.from_response(response, body_str, request_summary, attempts: attempts)
    end

    def execute_request(method_upper, uri, body, opts)
      cache_key = cache_key_for(method_upper, uri, opts)
      required_keys = opts.fetch(:required_keys, [])
      cached = cache_lookup(method_upper, cache_key, opts)
      # why: an entry stored by a call that required fewer keys is no answer to this one
      return cached unless cached.nil? || Answers.missing_key(cached, required_keys)

      request_summary = build_request_summary(method_upper, uri, body)
      response, body_str, attempts = perform_with_retries(method_upper, uri, body, opts, request_summary)

      record_rate_limit(response)
      @last_request_id = response['x-request-id'] || response['X-Request-Id']

      status = response.code.to_i
      if status >= 200 && status < 300
        # why: the server has changed, whether or not this answer can be read
        bust_cache_for_mutation(method_upper, uri)
        failed = { http_status: status, request_id: last_request_id, response_body: body_str,
                   request_summary: request_summary, attempts: attempts }
        parsed = parse_json(body_str, required_keys, failed)
        cache_store(method_upper, cache_key, parsed, opts)
        return parsed
      end

      raise ApiError.from_response(response, body_str, request_summary, attempts: attempts)
    end

    def default_user_agent
      "tesote-sdk-rb/#{TesoteSdk::VERSION} (ruby/#{RUBY_VERSION})"
    end

    def build_uri(path, query)
      joined = "#{base_url}/#{version_segment}/#{path.to_s.sub(%r{\A/+}, '')}"
      uri = URI.parse(joined)
      if query && !query.empty?
        uri.query = URI.encode_www_form(stringify_query(query))
      end
      uri
    end

    def build_unversioned_uri(path, query)
      joined = "#{base_url}/#{path.to_s.sub(%r{\A/+}, '')}"
      uri = URI.parse(joined)
      if query && !query.empty?
        uri.query = URI.encode_www_form(stringify_query(query))
      end
      uri
    end

    def stringify_query(query)
      query.each_with_object([]) do |(key, value), acc|
        next if value.nil?

        if value.is_a?(Array)
          value.each { |v| acc << [key.to_s, v.to_s] }
        else
          acc << [key.to_s, value.to_s]
        end
      end
    end

    def perform_with_retries(method, uri, body, opts, request_summary)
      attempt = 0
      mutation = MUTATING_METHODS.include?(method)
      retry_safe = opts.fetch(:retry_safe, !mutation)
      idempotency_key = opts[:idempotency_key]
      idempotency_key = SecureRandom.uuid if mutation && idempotency_key.nil?

      loop do
        attempt += 1
        begin
          response, body_str = send_once(method, uri, body, opts, idempotency_key)
        rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Errno::ETIMEDOUT => e
          raise wrap_timeout(e, request_summary, attempt) if !retry_safe || attempt >= max_attempts

          sleep_for(backoff_delay(attempt))
          next
        rescue OpenSSL::SSL::SSLError => e
          raise TlsError.new("TLS error: #{e.message}", request_summary: request_summary, attempts: attempt, cause: e)
        rescue Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH,
               Errno::ENETUNREACH, Errno::EPIPE, SocketError, IOError,
               Net::HTTPBadResponse, Net::ProtocolError => e
          raise wrap_network(e, request_summary, attempt) if !retry_safe || attempt >= max_attempts

          sleep_for(backoff_delay(attempt))
          next
        end

        wait = attempt < max_attempts ? wait_before_retry(response, body_str, retry_safe, attempt) : nil
        if wait
          sleep_for(wait)
          next
        end

        return [response, body_str, attempt]
      end
    end

    # Seconds until the same request may go out again after this answer; nil when it may not.
    #
    # 429 means the API refused the request before acting on it. After 502, 503 and 504 it may
    # have acted, so only a request that is safe to repeat goes again.
    def wait_before_retry(response, body_str, retry_safe, attempt)
      status = response.code.to_i
      return unless RETRYABLE_STATUSES.include?(status) && (retry_safe || status == 429)

      envelope = ApiError.envelope(body_str)
      return if NEVER_RETRIED_CODES.include?(envelope['error_code'])

      wait = ApiError.retry_wait(response, envelope['retry_after'])
      return backoff_delay(attempt) if wait.nil?

      wait if wait <= MAX_RETRY_AFTER
    end

    def send_once(method, uri, body, opts, idempotency_key)
      request_obj = build_request(method, uri, body, opts, idempotency_key)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == 'https')
      http.open_timeout = open_timeout
      http.read_timeout = read_timeout
      # why: Net::HTTP repeats some requests on its own; perform_with_retries decides that here
      http.max_retries = 0

      log(:request, method: method, path: uri.request_uri, headers: redact_headers(request_obj))
      response = http.request(request_obj)
      body_str = response.body.to_s
      log(:response, status: response.code, request_id: response['x-request-id'])
      [response, body_str]
    end

    def build_request(method, uri, body, opts, idempotency_key)
      klass = case method
              when 'GET' then Net::HTTP::Get
              when 'POST' then Net::HTTP::Post
              when 'PUT' then Net::HTTP::Put
              when 'PATCH' then Net::HTTP::Patch
              when 'DELETE' then Net::HTTP::Delete
              else raise ArgumentError, "unsupported HTTP method: #{method}"
              end
      req = klass.new(uri.request_uri)
      req['Authorization'] = "Bearer #{api_key}"
      req['Accept'] = 'application/json'
      req['User-Agent'] = user_agent
      req['Idempotency-Key'] = idempotency_key if idempotency_key
      apply_extra_headers(req, opts[:extra_headers])
      if MUTATING_METHODS.include?(method)
        # why: the API answers 415 to a mutation without it, an empty one included
        req['Content-Type'] = 'application/json'
        req.body = body.is_a?(String) ? body : JSON.generate(body) unless body.nil?
      end
      req
    end

    def apply_extra_headers(req, headers)
      return if headers.nil?

      headers.each { |k, v| req[k.to_s] = v.to_s }
    end

    def wrap_network(error, request_summary, attempts)
      NetworkError.new("network error: #{error.class}: #{error.message}",
                       request_summary: request_summary,
                       attempts: attempts,
                       cause: error)
    end

    def wrap_timeout(error, request_summary, attempts)
      TimeoutError.new("timeout: #{error.class}: #{error.message}",
                       request_summary: request_summary,
                       attempts: attempts,
                       cause: error)
    end

    def backoff_delay(attempt)
      capped = [base_delay * (2**(attempt - 1)), max_delay].min
      jitter = @randomizer.call(capped)
      [capped + jitter, max_delay].min
    end

    def sleep_for(seconds)
      return if seconds.nil? || seconds <= 0

      @sleeper.call(seconds)
    end

    def record_rate_limit(response)
      limit = response['x-ratelimit-limit'] || response['X-RateLimit-Limit']
      remaining = response['x-ratelimit-remaining'] || response['X-RateLimit-Remaining']
      reset = response['x-ratelimit-reset'] || response['X-RateLimit-Reset']
      return if limit.nil? && remaining.nil? && reset.nil?

      @last_rate_limit = RateLimitInfo.new(
        limit: parse_int(limit),
        remaining: parse_int(remaining),
        reset: parse_int(reset)
      )
    end

    def parse_int(value)
      return nil if value.nil?

      Integer(value)
    rescue ArgumentError, TypeError
      nil
    end

    # Raises on a success body that is not JSON or lacks a required key: half an answer is not
    # an empty one. `failed` are the fields of the error.
    def parse_json(body_str, required_keys, failed)
      parsed = body_str.empty? ? nil : JSON.parse(body_str)
      missing = Answers.missing_key(parsed, required_keys)
      return parsed if missing.nil?

      summary = failed[:request_summary]
      raise TransportError.new("#{summary[:method]} #{summary[:path]} answered without a valid \"#{missing}\"",
                               error_code: 'INVALID_RESPONSE', **failed)
    rescue JSON::ParserError => e
      raise TransportError.new("the API answered #{failed[:http_status]} with a body that is not valid JSON",
                               error_code: 'INVALID_RESPONSE', cause: e, **failed)
    end

    def cache_key_for(method, uri, opts)
      return nil if cache_backend.nil?
      return nil unless method == 'GET'
      return nil if opts[:cache] == false
      return nil unless opts[:cache].is_a?(Hash)

      # why: a cache backend can be shared by clients of different keys; the digest of what is
      # sent keeps their answers apart without storing a key
      authorization = build_request(method, uri, nil, opts, nil)['Authorization']
      [method, uri.to_s, Digest::SHA256.hexdigest(authorization)].join('|')
    end

    def cache_lookup(_method, cache_key, opts)
      return nil if cache_key.nil?
      return nil if opts[:cache] == false

      cache_backend.read(cache_key)
    end

    def cache_store(method, cache_key, parsed, opts)
      return if cache_key.nil?
      return unless method == 'GET'
      return unless opts[:cache].is_a?(Hash)

      ttl = opts[:cache][:ttl] || opts[:cache]['ttl']
      return if ttl.nil?

      cache_backend.write(cache_key, parsed, ttl: ttl)
    end

    def bust_cache_for_mutation(method, _uri)
      return if cache_backend.nil?
      return unless MUTATING_METHODS.include?(method)
      return unless cache_backend.respond_to?(:clear)

      cache_backend.clear
    end

    def log(event, payload)
      return if logger.nil?

      # why: a misbehaving user logger must never break the request path
      begin
        logger.call(event, payload)
      rescue NoMethodError, ArgumentError, TypeError
        nil
      end
    end
  end
end
