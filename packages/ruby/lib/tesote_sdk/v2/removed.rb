module TesoteSdk
  module V2
    # @api private
    module Removed
      module_function

      # The error of a method whose endpoint the API has taken away. Nothing was sent.
      def error(method)
        EndpointRemovedError.new(
          "#{method}: the API no longer has this endpoint, and no other replaces it",
          error_code: 'ENDPOINT_REMOVED'
        )
      end
    end
  end
end
