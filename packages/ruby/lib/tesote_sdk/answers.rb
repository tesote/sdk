module TesoteSdk
  # The keys each JSON answer must have. Without one of them it is not the answer the SDK reads
  # and would look empty. A dot goes inside, into every entry of a list. bin/check_parity.py
  # compares them with the API description in spec/.
  module Answers
    KEYS = {
      'GET /status' => %w[status],
      'GET /whoami' => %w[client],
      'GET /v1/accounts' => %w[accounts pagination],
      'GET /v1/accounts/{account_id}' => %w[account],
      'GET /v1/accounts/{account_id}/transactions' => %w[transactions pagination],
      'GET /v1/transactions/{transaction_id}' => %w[transaction],
      'GET /v2/status' => %w[status],
      'GET /v2/whoami' => %w[client],
      'GET /v2/accounts' => %w[accounts pagination],
      'GET /v2/accounts/{account_id}' => %w[account],
      'POST /v2/accounts/{account_id}/sync' => %w[sync_session_id],
      'GET /v2/accounts/{account_id}/transactions' => %w[transactions pagination],
      'POST /v2/accounts/{account_id}/transactions/sync' => %w[added modified removed has_more],
      'GET /v2/accounts/{account_id}/sync_sessions' => %w[sessions],
      'GET /v2/accounts/{account_id}/sync_sessions/{session_id}' => %w[id],
      'POST /v2/transactions/sync' => %w[added modified removed has_more],
      'POST /v2/transactions/bulk' => %w[results.account_id results.transactions results.pagination.per_page],
      'GET /v2/transactions/search' => %w[transactions pagination],
      'GET /v2/transactions/{transaction_id}' => %w[transaction]
    }.freeze

    module_function

    # The first of `keys` that the answer does not have, or has as nil; nil when it has them all.
    def missing_key(answer, keys)
      keys.find { |key| !key?(answer, key.split('.')) }
    end

    def key?(value, path)
      return !value.nil? if path.empty?
      return false unless value.is_a?(Hash)

      name, *rest = path
      inside = value[name]
      return inside.all? { |entry| key?(entry, rest) } if rest.any? && inside.is_a?(Array)

      key?(inside, rest)
    end
    private_class_method :key?
  end
end
