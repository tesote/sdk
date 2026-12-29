require 'json'

module TesoteSdk
  # Base class. Catch-all only as last resort.
  class Error < StandardError
    attr_reader :error_code, :http_status, :request_id, :error_id,
                :retry_after, :response_body, :request_summary, :attempts

    def initialize(message,
                   error_code: nil,
                   http_status: nil,
                   request_id: nil,
                   error_id: nil,
                   retry_after: nil,
                   response_body: nil,
                   request_summary: nil,
                   attempts: nil,
                   cause: nil)
      super(message)
      @error_code = error_code
      @http_status = http_status
      @request_id = request_id
      @error_id = error_id
      @retry_after = retry_after
      @response_body = response_body
      @request_summary = request_summary
      @attempts = attempts
      @cause_override = cause
    end

    def cause
      @cause_override || super
    end

    def to_h
      {
        error_code: error_code,
        message: message,
        http_status: http_status,
        request_id: request_id,
        error_id: error_id,
        retry_after: retry_after,
        response_body: response_body,
        request_summary: request_summary,
        attempts: attempts
      }
    end

    def inspect
      parts = [
        "code=#{error_code.inspect}",
        "status=#{http_status.inspect}",
        "request_id=#{request_id.inspect}",
        "attempts=#{attempts.inspect}"
      ].join(' ')
      "#<#{self.class.name}: #{message} (#{parts})>"
    end
  end

  # Bad SDK config or a bad argument; raised before anything is sent.
  class ConfigError < Error; end

  # Calling a method whose upstream endpoint is gone in this version.
  class EndpointRemovedError < Error; end

  # Server returned a usable HTTP response with an error.
  class ApiError < Error
    # Map error_code → typed subclass. Unknown codes fall back to ApiError.
    CODE_REGISTRY = {} # rubocop:disable Style/MutableConstant -- registered via .register at load time

    def self.register(code, klass)
      CODE_REGISTRY[code] = klass
    end

    # why: single dispatcher used by Transport — keeps mapping logic out of caller paths.
    def self.from_response(response, body, request_summary, attempts: 1)
      envelope = envelope(body)
      error_code = envelope['error_code']
      message = envelope['error'] || synthesize_message(response)
      error_id = envelope['error_id']
      retry_after_value = parse_retry_after(response, envelope['retry_after'])
      request_id = response['x-request-id'] || response['X-Request-Id']
      http_status = response.code.to_i

      klass = pick_class(http_status, error_code)
      klass.new(
        message,
        error_code: error_code,
        http_status: http_status,
        request_id: request_id,
        error_id: error_id,
        retry_after: retry_after_value,
        response_body: body,
        request_summary: request_summary,
        attempts: attempts
      )
    end

    def self.pick_class(http_status, error_code)
      return CODE_REGISTRY[error_code] if error_code && CODE_REGISTRY.key?(error_code)
      return ServiceUnavailableError if http_status == 503

      ApiError
    end

    # The error the API describes in its answer; empty when there is none, as from a proxy.
    def self.envelope(body)
      parsed = parse_body(body)
      parsed.is_a?(Hash) ? parsed : {}
    end

    def self.parse_body(body)
      return nil if body.nil? || body.empty?

      JSON.parse(body)
    rescue JSON::ParserError
      nil
    end

    def self.synthesize_message(response)
      "HTTP #{response.code} #{response.message}"
    end

    # The seconds that the API asks to wait, rounded up; nil when it does not say.
    def self.parse_retry_after(response, envelope_value)
      retry_wait(response, envelope_value)&.ceil
    end

    # .parse_retry_after to the fraction, which is how long the transport waits.
    def self.retry_wait(response, envelope_value)
      parse_seconds(response['retry-after']) || parse_seconds(envelope_value)
    end

    def self.parse_seconds(value)
      seconds = Float(value, exception: false)
      return if seconds.nil? || seconds.nan? || seconds.negative?

      [seconds, Float::MAX].min
    end
    private_class_method :parse_seconds
  end

  # 401
  class UnauthorizedError < ApiError; end
  class ApiKeyRevokedError < ApiError; end

  # 403
  class WorkspaceSuspendedError < ApiError; end
  class AccountDisabledError < ApiError; end
  class HistorySyncForbiddenError < ApiError; end
  # The API key may not read this account.
  class ForbiddenAccountScopeError < ApiError; end
  # The API key may not do this.
  class ForbiddenActionScopeError < ApiError; end

  # 404
  class NotFoundError < ApiError; end
  class AccountNotFoundError < NotFoundError; end
  class TransactionNotFoundError < NotFoundError; end
  class SyncSessionNotFoundError < NotFoundError; end
  class PaymentMethodNotFoundError < NotFoundError; end
  class TransactionOrderNotFoundError < NotFoundError; end
  class BatchNotFoundError < NotFoundError; end
  class CategoryNotFoundError < NotFoundError; end
  class CounterpartyNotFoundError < NotFoundError; end
  class LegalEntityNotFoundError < NotFoundError; end
  class WebhookNotFoundError < NotFoundError; end
  class BankConnectionNotFoundError < NotFoundError; end

  # 409
  class MutationDuringPaginationError < ApiError; end
  class SyncInProgressError < ApiError; end
  class InvalidOrderStateError < ApiError; end

  # 422 / 400
  class UnprocessableContentError < ApiError; end
  class InvalidDateRangeError < ApiError; end
  class MissingDateRangeError < ApiError; end
  class InvalidCursorError < ApiError; end
  class InvalidCountError < ApiError; end
  class InvalidLimitError < ApiError; end
  class InvalidQueryError < ApiError; end
  class ValidationError < ApiError; end
  class BatchValidationError < ApiError; end
  class BankSubmissionError < ApiError; end
  # The message lists the values the API takes.
  class InvalidStatusError < ApiError; end
  # No bank connection of the account can be synced.
  class AccountNotSyncableError < UnprocessableContentError; end

  # 429
  class RateLimitExceededError < ApiError; end
  class SyncRateLimitExceededError < ApiError; end

  # 500
  class InternalServerError < ApiError; end

  # 503
  class ServiceUnavailableError < ApiError; end
  class BankUnderMaintenanceError < ServiceUnavailableError; end
  # Too slow on the server. Narrow the query; it is not retried.
  class QueryTimeoutError < ServiceUnavailableError; end

  ApiError.register('UNAUTHORIZED', UnauthorizedError)
  ApiError.register('API_KEY_REVOKED', ApiKeyRevokedError)
  ApiError.register('WORKSPACE_SUSPENDED', WorkspaceSuspendedError)
  ApiError.register('ACCOUNT_DISABLED', AccountDisabledError)
  ApiError.register('HISTORY_SYNC_FORBIDDEN', HistorySyncForbiddenError)
  ApiError.register('FORBIDDEN_ACCOUNT_SCOPE', ForbiddenAccountScopeError)
  ApiError.register('FORBIDDEN_ACTION_SCOPE', ForbiddenActionScopeError)

  ApiError.register('ACCOUNT_NOT_FOUND', AccountNotFoundError)
  ApiError.register('TRANSACTION_NOT_FOUND', TransactionNotFoundError)
  ApiError.register('SYNC_SESSION_NOT_FOUND', SyncSessionNotFoundError)
  ApiError.register('PAYMENT_METHOD_NOT_FOUND', PaymentMethodNotFoundError)
  ApiError.register('TRANSACTION_ORDER_NOT_FOUND', TransactionOrderNotFoundError)
  ApiError.register('BATCH_NOT_FOUND', BatchNotFoundError)
  ApiError.register('CATEGORY_NOT_FOUND', CategoryNotFoundError)
  ApiError.register('COUNTERPARTY_NOT_FOUND', CounterpartyNotFoundError)
  ApiError.register('LEGAL_ENTITY_NOT_FOUND', LegalEntityNotFoundError)
  ApiError.register('WEBHOOK_NOT_FOUND', WebhookNotFoundError)
  ApiError.register('BANK_CONNECTION_NOT_FOUND', BankConnectionNotFoundError)

  ApiError.register('MUTATION_CONFLICT', MutationDuringPaginationError)
  ApiError.register('SYNC_IN_PROGRESS', SyncInProgressError)
  ApiError.register('INVALID_ORDER_STATE', InvalidOrderStateError)

  ApiError.register('UNPROCESSABLE_CONTENT', UnprocessableContentError)
  ApiError.register('INVALID_DATE_RANGE', InvalidDateRangeError)
  ApiError.register('MISSING_DATE_RANGE', MissingDateRangeError)
  ApiError.register('INVALID_CURSOR', InvalidCursorError)
  ApiError.register('INVALID_COUNT', InvalidCountError)
  ApiError.register('INVALID_LIMIT', InvalidLimitError)
  ApiError.register('INVALID_QUERY', InvalidQueryError)
  ApiError.register('VALIDATION_ERROR', ValidationError)
  ApiError.register('BATCH_VALIDATION_ERROR', BatchValidationError)
  ApiError.register('BANK_SUBMISSION_ERROR', BankSubmissionError)
  ApiError.register('INVALID_STATUS', InvalidStatusError)
  ApiError.register('ACCOUNT_NOT_SYNCABLE', AccountNotSyncableError)

  ApiError.register('RATE_LIMIT_EXCEEDED', RateLimitExceededError)
  ApiError.register('SYNC_RATE_LIMIT_EXCEEDED', SyncRateLimitExceededError)

  ApiError.register('INTERNAL_ERROR', InternalServerError)
  ApiError.register('BANK_UNDER_MAINTENANCE', BankUnderMaintenanceError)
  ApiError.register('QUERY_TIMEOUT', QueryTimeoutError)

  # Transport-level failures: no usable HTTP response.
  class TransportError < Error; end
  class NetworkError < TransportError; end
  class TimeoutError < TransportError; end
  class TlsError < TransportError; end
end
