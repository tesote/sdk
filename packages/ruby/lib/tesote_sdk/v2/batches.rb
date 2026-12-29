require_relative 'removed'

module TesoteSdk
  module V2
    # @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError.
    # rubocop:disable-next Lint/UnusedMethodArgument -- the signatures stay as they were
    class Batches
      def initialize(transport)
        @transport = transport
      end

      def create(account_id, orders:, opts: {})
        raise Removed.error('batches.create')
      end

      def get(account_id, batch_id, opts: {})
        raise Removed.error('batches.get')
      end

      def approve(account_id, batch_id, opts: {})
        raise Removed.error('batches.approve')
      end

      def submit(account_id, batch_id, token: nil, opts: {})
        raise Removed.error('batches.submit')
      end

      def cancel(account_id, batch_id, opts: {})
        raise Removed.error('batches.cancel')
      end
    end
  end
end
