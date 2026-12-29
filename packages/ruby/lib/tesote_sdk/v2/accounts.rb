module TesoteSdk
  module V2
    class Accounts
      INDEX_CACHE_TTL = 60
      SHOW_CACHE_TTL = 300

      def initialize(transport)
        @transport = transport
      end

      # GET /v2/accounts
      def list(query = {}, opts: {})
        body = Operations.call(@transport, 'GET /v2/accounts',
                               expects: 'accounts', params: query, opts: with_cache(opts, INDEX_CACHE_TTL))
        Models::AccountList.from_hash(body)
      end

      # GET /v2/accounts/{id}
      def get(id, opts: {})
        raise ArgumentError, 'id is required' if id.nil? || id.to_s.empty?

        body = Operations.call(@transport, 'GET /v2/accounts/{account_id}', id,
                               expects: 'account', opts: with_cache(opts, SHOW_CACHE_TTL))
        Models::Account.from_hash(body['account'])
      end

      # POST /v2/accounts/{id}/sync
      # Triggers an async sync; returns SyncStartResult (status: pending). It opens a session at
      # the bank, so it is not sent again when its answer is lost.
      def sync(id, opts: {})
        raise ArgumentError, 'id is required' if id.nil? || id.to_s.empty?

        body = Operations.call(@transport, 'POST /v2/accounts/{account_id}/sync', id,
                               expects: 'sync_session_id', opts: opts)
        Models::SyncStartResult.from_hash(body)
      end

      private

      def with_cache(opts, ttl)
        return opts if opts.key?(:cache)

        opts.merge(cache: { ttl: ttl })
      end
    end
  end
end
