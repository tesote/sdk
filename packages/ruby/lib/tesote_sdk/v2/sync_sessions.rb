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
                               expects: 'sessions', params: query, opts: opts)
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

      # Walks pages via offset pagination; yields OffsetPage per call.
      def each_page(account_id, query = {}, opts: {}, page_size: 50, &block)
        return enum_for(:each_page, account_id, query, opts: opts, page_size: page_size) unless block

        enum = Pagination::OffsetEnumerator.new(start_query: query, limit: page_size) do |q|
          list(account_id, q, opts: opts)
        end
        enum.each(&block)
      end

      # GET /v2/accounts/{id}/sync_sessions/{session_id}
      def get(account_id, session_id, opts: {})
        raise ArgumentError, 'account_id is required' if account_id.nil? || account_id.to_s.empty?
        raise ArgumentError, 'session_id is required' if session_id.nil? || session_id.to_s.empty?

        body = Operations.call(@transport, 'GET /v2/accounts/{account_id}/sync_sessions/{session_id}',
                               account_id, session_id, expects: 'id', opts: opts)
        Models::SyncSession.from_hash(body)
      end
    end
  end
end
