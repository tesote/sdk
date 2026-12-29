module TesoteSdk
  module V2
    # Wraps the transaction operations of v2. See Operations::PARAMETERS for the parameters
    # each one takes; any other raises a ConfigError.
    class Transactions
      INDEX_CACHE_TTL = 60
      SHOW_CACHE_TTL = 300
      SEARCH_MAX_PER_PAGE = 250
      BULK_MAX_PER_PAGE = 1000
      # What a search takes and the API does not count as a filter.
      NO_FILTER = %i[page per_page limit offset start_date end_date].freeze
      private_constant :NO_FILTER

      def initialize(transport)
        @transport = transport
      end

      # GET /v2/accounts/{id}/transactions
      def list_for_account(account_id, query = {}, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?

        merged = opts.key?(:cache) ? opts : opts.merge(cache: { ttl: INDEX_CACHE_TTL })
        body = Operations.call(@transport, 'GET /v2/accounts/{account_id}/transactions', account_id,
                               params: query, opts: merged)
        Models::TransactionList.from_hash(body)
      end

      # Cursor pagination over list_for_account; yields TransactionList pages. With only
      # transactions_before_id it goes backwards from that transaction, newest first.
      def each_page_for_account(account_id, query = {}, opts: {}, &block)
        return enum_for(:each_page_for_account, account_id, query, opts: opts) unless block

        enum = Pagination::CursorEnumerator.new(start_query: query) do |q|
          list_for_account(account_id, q, opts: opts)
        end
        enum.each(&block)
      end

      # GET /v2/accounts/{id}/transactions/export
      # Returns a Transport::RawResponse (file body, Content-Type, filename). It takes the
      # filters of the list, but has no pages: scope, page, per_page and the cursors raise.
      def export(account_id, query = {}, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?

        Operations.download(@transport, 'GET /v2/accounts/{account_id}/transactions/export', account_id,
                            params: query, opts: opts)
      end

      # POST /v2/accounts/{id}/transactions/sync
      #
      # cursor is the next_cursor of the page before. Without it, or with 'now', the API goes on
      # from the position it stored for this API key and moves it, so such a call is never sent
      # twice. options: raises for include_running_balance, which a setting of the workspace
      # decides.
      def sync(account_id, count: nil, cursor: nil, options: nil, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?

        body = Operations.call(@transport, 'POST /v2/accounts/{account_id}/transactions/sync', account_id,
                               params: { count: count, cursor: cursor, **sync_options(options) },
                               opts: sync_opts(cursor, opts))
        Models::SyncResult.from_hash(body)
      end

      # POST /v2/transactions/sync, the older route: #sync with the account in the body.
      # account_id: is required.
      def sync_legacy(account_id: nil, count: nil, cursor: nil, options: nil, opts: {})
        raise Operations.invalid_argument('account_id is required') if account_id.nil? || account_id.to_s.empty?

        body = Operations.call(@transport, 'POST /v2/transactions/sync',
                               params: { tesote_account_id: account_id, count: count, cursor: cursor,
                                         **sync_options(options) },
                               opts: sync_opts(cursor, opts))
        Models::SyncResult.from_hash(body)
      end

      # GET /v2/transactions/{id}
      def get(id, opts: {})
        raise ArgumentError, 'id is required' if id.nil? || id.to_s.empty?

        merged = opts.key?(:cache) ? opts : opts.merge(cache: { ttl: SHOW_CACHE_TTL })
        body = Operations.call(@transport, 'GET /v2/transactions/{transaction_id}', id,
                               opts: merged)
        Models::Transaction.from_hash(body['transaction'])
      end

      # POST /v2/transactions/bulk: one page for each of up to 100 accounts.
      # limit is another name for per_page (up to 1000). offset is sent as page, so it must be a
      # multiple of limit.
      def bulk(account_ids:, page: nil, per_page: nil, limit: nil, offset: nil,
               start_date: nil, end_date: nil, opts: {})
        raise ArgumentError, 'account_ids is required and must not be empty' if account_ids.nil? || account_ids.empty?

        params = { account_ids: account_ids, page: page, per_page: per_page, limit: limit, offset: offset,
                   start_date: start_date, end_date: end_date }
        # why: it only reads; POST carries the list of accounts
        body = Operations.call(@transport, 'POST /v2/transactions/bulk',
                               params: Operations.to_page(params, BULK_MAX_PER_PAGE),
                               opts: { retry_safe: true }.merge(opts))
        Models::BulkResult.from_hash(body)
      end

      # GET /v2/transactions/search: across every account the API key can read.
      # Pass q:, account_id: or one of the filters of the list as keyword args; a page,
      # start_date and end_date alone are not enough. A search has no scope and no cursors.
      # account_id is another name for tesote_account_id, limit for per_page (up to 250).
      # offset is sent as page, so it must be a multiple of limit.
      # `opts:` is the transport options hash.
      def search(opts: {}, **filters)
        filters = filters.compact
        if filters.reject { |name, value| NO_FILTER.include?(name) || value.to_s.empty? }.empty?
          raise ArgumentError, 'a search needs q, account_id or a filter; ' \
                               'to the API a page, start_date and end_date are none'
        end

        account_id = filters.delete(:account_id)
        if account_id && filters.key?(:tesote_account_id)
          raise Operations.invalid_argument('give tesote_account_id or account_id, not both')
        end

        filters[:tesote_account_id] = account_id if account_id
        body = Operations.call(@transport, 'GET /v2/transactions/search',
                               params: Operations.to_page(filters, SEARCH_MAX_PER_PAGE),
                               opts: opts)
        Models::SearchResult.from_hash(body)
      end

      private

      def sync_options(options)
        given = (options || {}).compact.transform_keys(&:to_sym)
        return given unless given.key?(:include_running_balance)

        raise Operations.invalid_argument(
          'include_running_balance is not a parameter: a setting of the workspace decides'
        )
      end

      def sync_opts(cursor, opts)
        own_position = !['', 'now'].include?(cursor.to_s.strip)
        { retry_safe: own_position }.merge(opts)
      end
    end
  end
end
