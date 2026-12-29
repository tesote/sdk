module TesoteSdk
  module V1
    # GET /status, GET /whoami — both live under the API root, NOT under /v1.
    class Status
      def initialize(transport)
        @transport = transport
      end

      # GET /status (no auth required, but transport always sends it — server
      # ignores when not required).
      def status(opts: {})
        body = Operations.call(@transport, 'GET /status', expects: 'status', opts: opts)
        Models::StatusResult.from_hash(body)
      end

      # GET /whoami
      def whoami(opts: {})
        body = Operations.call(@transport, 'GET /whoami', expects: 'client', opts: opts)
        Models::Whoami.from_hash(body)
      end
    end
  end
end
