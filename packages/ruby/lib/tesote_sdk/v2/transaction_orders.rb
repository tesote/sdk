require_relative 'removed'

module TesoteSdk
  module V2
    # @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError.
    # rubocop:disable-next Lint/UnusedMethodArgument -- the signatures stay as they were
    class TransactionOrders
      def initialize(transport)
        @transport = transport
      end

      def list(account_id, query = {}, opts: {})
        raise Removed.error('transaction_orders.list')
      end

      def get(account_id, order_id, opts: {})
        raise Removed.error('transaction_orders.get')
      end

      def create(account_id, order:, opts: {})
        raise Removed.error('transaction_orders.create')
      end

      def submit(account_id, order_id, token: nil, opts: {})
        raise Removed.error('transaction_orders.submit')
      end

      def cancel(account_id, order_id, opts: {})
        raise Removed.error('transaction_orders.cancel')
      end
    end
  end
end
