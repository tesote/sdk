require_relative 'removed'

module TesoteSdk
  module V2
    # @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError.
    # rubocop:disable-next Lint/UnusedMethodArgument -- the signatures stay as they were
    class PaymentMethods
      def initialize(transport)
        @transport = transport
      end

      def list(query = {}, opts: {})
        raise Removed.error('payment_methods.list')
      end

      def get(id, opts: {})
        raise Removed.error('payment_methods.get')
      end

      def create(payment_method:, opts: {})
        raise Removed.error('payment_methods.create')
      end

      def update(id, payment_method:, opts: {})
        raise Removed.error('payment_methods.update')
      end

      def delete(id, opts: {})
        raise Removed.error('payment_methods.delete')
      end
    end
  end
end
