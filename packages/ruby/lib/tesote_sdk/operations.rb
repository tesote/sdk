require 'erb'

require_relative 'errors'

module TesoteSdk
  # Every operation the SDK calls and every parameter name it may send with it.
  # bin/check_parity.py compares this table with the API description in spec/, and
  # .call sends nothing that is not in it.
  #
  # @api private
  module Operations
    PARAMETERS = {
      'GET /status' => [],
      'GET /whoami' => [],
      'GET /v1/accounts' => %w[page per_page sort include],
      'GET /v1/accounts/{account_id}' => [],
      'GET /v1/accounts/{account_id}/transactions' => %w[
        start_date end_date scope page per_page transactions_after_id transactions_before_id
      ],
      'GET /v1/transactions/{transaction_id}' => [],
      'GET /v2/status' => [],
      'GET /v2/whoami' => [],
      'GET /v2/accounts' => %w[page per_page sort include],
      'GET /v2/accounts/{account_id}' => [],
      'POST /v2/accounts/{account_id}/sync' => [],
      'GET /v2/accounts/{account_id}/transactions' => %w[
        start_date end_date scope page per_page transactions_after_id transactions_before_id
        transaction_date_after transaction_date_before created_after updated_after
        amount_min amount_max amount status category_id counterparty_id q type reference_code
        external_service_id
      ],
      'GET /v2/accounts/{account_id}/transactions/export' => %w[
        format bom start_date end_date
        transaction_date_after transaction_date_before created_after updated_after
        amount_min amount_max amount status category_id counterparty_id q type reference_code
        external_service_id
      ],
      'POST /v2/accounts/{account_id}/transactions/sync' => %w[count cursor],
      'GET /v2/accounts/{account_id}/sync_sessions' => %w[status limit offset],
      'GET /v2/accounts/{account_id}/sync_sessions/{session_id}' => [],
      'POST /v2/transactions/sync' => %w[tesote_account_id count cursor],
      'POST /v2/transactions/bulk' => %w[account_ids page per_page start_date end_date],
      'GET /v2/transactions/search' => %w[
        q tesote_account_id page per_page start_date end_date
        transaction_date_after transaction_date_before created_after updated_after
        amount_min amount_max amount status category_id counterparty_id type reference_code
        external_service_id
      ],
      'GET /v2/transactions/{transaction_id}' => []
    }.freeze

    # What the API takes no less than one of.
    SIZES = %w[per_page limit].freeze

    # Rows per page when neither limit nor per_page is given.
    DEFAULT_PER_PAGE = 50

    module_function

    # Sends the operation and returns the parsed object, which has the keys of Answers::KEYS.
    # `params` go in the query of a GET, in the body of anything else.
    def call(transport, operation, *ids, params: {}, opts: {})
      opts = opts.merge(required_keys: Answers::KEYS.fetch(operation))
      verb, path, request = prepare(operation, ids, params, opts)
      transport.request_unversioned(verb, path, **request)
    end

    # .call for a file: returns the Transport::RawResponse.
    def download(transport, operation, *ids, params: {}, opts: {})
      verb, path, request = prepare(operation, ids, params, opts)
      transport.request_raw_unversioned(verb, path, **request)
    end

    # Gives limit/offset as the page/per_page the API reads. Raises when they do not name
    # exactly one page.
    def to_page(params, max_per_page)
      paged = params.compact.transform_keys(&:to_s)
      limit = paged.delete('limit')
      offset = paged.delete('offset')
      return paged if limit.nil? && offset.nil?

      if paged.key?('page') || paged.key?('per_page')
        raise invalid_argument('give page and per_page, or limit and offset, not both')
      end

      paged.merge(page_of(limit || DEFAULT_PER_PAGE, offset || 0, max_per_page))
    end

    def page_of(limit, offset, max_per_page)
      unless limit.is_a?(Integer) && limit.between?(1, max_per_page)
        raise invalid_argument("limit must be a whole number from 1 to #{max_per_page}")
      end
      unless offset.is_a?(Integer) && !offset.negative? && (offset % limit).zero?
        raise invalid_argument("offset must be a multiple of limit (#{limit}): the API pages by page")
      end

      { 'per_page' => limit, 'page' => (offset / limit) + 1 }
    end
    private_class_method :page_of

    def invalid_argument(message)
      ConfigError.new(message, error_code: 'INVALID_ARGUMENT')
    end

    def prepare(operation, ids, params, opts)
      verb, template = operation.split
      given = params.compact.transform_keys(&:to_s)
      unknown = given.keys - PARAMETERS.fetch(operation)
      unless unknown.empty?
        raise invalid_argument("#{operation} has no parameter #{unknown.join(', ')}; the API would ignore it")
      end

      given.slice(*SIZES).each do |name, size|
        raise invalid_argument("#{name} must be 1 or more") if size.to_i < 1
      end

      rest = ids.dup
      path = template.gsub(/\{\w+\}/) { ERB::Util.url_encode(rest.shift) }
      [verb, path, { (verb == 'GET' ? :query : :body) => given, opts: opts }]
    end
    private_class_method :prepare
  end
end
