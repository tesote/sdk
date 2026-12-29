module TesoteSdk
  # Generic pagination helpers. Resource clients return native model objects;
  # these enumerators wrap repeated calls so callers can iterate the full set
  # without re-implementing cursor or offset arithmetic.
  module Pagination
    # Cursor pagination (transactions index): walks `pagination.after_id` until
    # has_more is false. With only `transactions_before_id` in the query it walks
    # `pagination.before_id` instead, backwards from that transaction, newest first.
    # Yields the page so callers can read the response envelope as needed.
    class CursorEnumerator
      include Enumerable

      def initialize(start_query: {}, &fetch_page)
        raise ArgumentError, 'block (fetch_page) is required' unless block_given?

        @start_query = start_query.dup
        @fetch_page = fetch_page
      end

      def each
        return enum_for(:each) unless block_given?

        query = @start_query.transform_keys(&:to_sym)
        backwards = query[:transactions_before_id] && query[:transactions_after_id].nil?
        loop do
          page = @fetch_page.call(query)
          yield page

          pagination = pagination_hash(page)
          break unless pagination['has_more']

          cursor = pagination[backwards ? 'before_id' : 'after_id']
          break if cursor.nil? || cursor.to_s.empty?

          query = query.merge((backwards ? :transactions_before_id : :transactions_after_id) => cursor)
        end
      end

      private

      def pagination_hash(page)
        return {} if page.nil?

        if page.is_a?(Hash)
          (page['pagination'] || page[:pagination] || {}).transform_keys(&:to_s)
        elsif page.respond_to?(:pagination)
          to_pagination_hash(page.pagination)
        else
          {}
        end
      end

      def to_pagination_hash(value)
        return {} if value.nil?
        return value.transform_keys(&:to_s) if value.is_a?(Hash)
        return value.to_h.transform_keys(&:to_s) if value.respond_to?(:to_h)

        {}
      end
    end

    # Offset pagination: walks until has_more is false, advancing `offset` by the
    # items the page has: the API can give fewer than `limit`. A page that is a
    # hash advances it by `limit`. Yields each page.
    class OffsetEnumerator
      include Enumerable

      def initialize(start_query: {}, limit: 50, &fetch_page)
        raise ArgumentError, 'block (fetch_page) is required' unless block_given?

        @start_query = start_query.dup
        @limit = limit
        @fetch_page = fetch_page
      end

      def each
        return enum_for(:each) unless block_given?

        start = @start_query.transform_keys(&:to_sym)
        offset = (start[:offset] || 0).to_i
        loop do
          query = start.merge(limit: @limit, offset: offset)
          page = @fetch_page.call(query)
          yield page

          break unless page_has_more?(page)

          offset += page.is_a?(Hash) ? @limit : page.items.size
        end
      end

      private

      def page_has_more?(page)
        return false if page.nil?
        return !!page['has_more'] if page.is_a?(Hash) && page.key?('has_more')
        return !!page[:has_more] if page.is_a?(Hash) && page.key?(:has_more)
        return !!page.has_more if page.respond_to?(:has_more)

        false
      end
    end
  end
end
