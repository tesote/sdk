module TesoteSdk
  module V2
    class SyncSessions
      DEFAULT_LIMIT = 50
      # The API gives at most this many sessions a page, also when asked for more.
      MAX_LIMIT = 100

      def initialize(transport)
        @transport = transport
      end

      # GET /v2/accounts/{id}/sync_sessions, newest first.
      def list(account_id, query = {}, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?

        body = Operations.call(@transport, 'GET /v2/accounts/{account_id}/sync_sessions', account_id,
                               params: query, opts: opts)
        sessions = Models::SyncSession.from_array(body['sessions'])
        page = query.compact.transform_keys(&:to_sym)
        limit = [page.fetch(:limit, DEFAULT_LIMIT).to_i, MAX_LIMIT].min
        Models::OffsetPage.new(
          items: sessions,
          limit: limit,
          offset: page.fetch(:offset, 0).to_i,
          has_more: sessions.size >= limit,
          total: body['total']
        )
      end

      # Walks pages via offset pagination; yields OffsetPage per call. page_size is another name
      # for the limit of the query; without either it is 50.
      def each_page(account_id, query = {}, opts: {}, page_size: nil, &block)
        return enum_for(:each_page, account_id, query, opts: opts, page_size: page_size) unless block

        limit = query.transform_keys(&:to_sym)[:limit]
        if limit && page_size && limit != page_size
          raise Operations.invalid_argument('page_size and limit are given, with different values')
        end

        enum = Pagination::OffsetEnumerator.new(start_query: query, limit: page_size || limit || DEFAULT_LIMIT) do |q|
          list(account_id, q, opts: opts)
        end
        enum.each(&block)
      end

      # GET /v2/accounts/{id}/sync_sessions/{session_id}
      def get(account_id, session_id, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?
        raise ArgumentError, 'session_id is required' if session_id.nil? || session_id.to_s.empty?

        body = Operations.call(@transport, 'GET /v2/accounts/{account_id}/sync_sessions/{session_id}',
                               account_id, session_id, opts: opts)
        Models::SyncSession.from_hash(body)
      end
    end
  end
end
