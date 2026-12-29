require 'support_api'

# Every iterator ends, or raises, and never asks for the same page twice.
RSpec.describe 'iterators' do
  def page(cursor)
    { transactions: [{ id: 't' }], pagination: { has_more: true, after_id: cursor, before_id: cursor } }
  end

  walks = {
    'v1' => ->(v1, _) { v1.accounts.each_transaction_page('a1') },
    'v2' => ->(_, v2) { v2.transactions.each_page_for_account('a1') },
    'v2 backwards' => ->(_, v2) { v2.transactions.each_page_for_account('a1', { transactions_before_id: 't0' }) },
    'v2 from a cursor' => ->(_, v2) { v2.transactions.each_page_for_account('a1', { 'transactions_after_id' => 't0' }) }
  }
  walks.each do |name, walk|
    [[nil], [''], %w[t1 t1], %w[t1 t2 t1], *([['t0']] if name.match?(/backwards|from/))].each do |cursors|
      it "raise when there are more transactions and the cursors are #{cursors}: #{name}" do
        answer_with(*cursors.map { |cursor| page(cursor) }, *Array.new(3) { page('t9') })
        pages = 0
        expect { walk.call(client(TesoteSdk::V1::Client), client).each { pages += 1 } }
          .to raise_error(TesoteSdk::TransportError) { |e| expect(e.error_code).to eq('INVALID_RESPONSE') }
        expect([pages, sent.size]).to eq([cursors.size, cursors.size])
      end
    end
  end

  it 'end with an empty page of sync sessions' do
    answer_with({ sessions: [{ id: 's1' }] }, { sessions: [] })
    pages = client.sync_sessions.each_page('a1', page_size: 1).to_a
    expect(pages.map { |found| found.items.size }).to eq([1, 0])
  end

  it 'end with an empty page, whatever has_more says' do
    empty = TesoteSdk::Models::OffsetPage.new(items: [], has_more: true)
    asked = 0
    enum = TesoteSdk::Pagination::OffsetEnumerator.new do
      (asked += 1) > 5 ? raise('asked again') : empty
    end
    expect(enum.to_a).to eq([empty])
  end

  it 'take the size of a page of sync sessions by either name, and not by both' do
    answer_with({ sessions: [] }, { sessions: [] })
    client.sync_sessions.each_page('a1', { limit: 7 }).to_a
    client.sync_sessions.each_page('a1', { 'limit' => 7 }, page_size: 7).to_a
    expect(sent.map { |request| request.query['limit'] }).to eq(%w[7 7])
    expect { client.sync_sessions.each_page('a1', { limit: 7 }, page_size: 8).to_a }
      .to raise_error(TesoteSdk::ConfigError)
  end

  [0, -1].each do |size|
    it "and lists refuse a page size of #{size} before anything is sent" do
      v1 = client(TesoteSdk::V1::Client)
      [
        -> { client.sync_sessions.each_page('a1', page_size: size).to_a },
        -> { client.sync_sessions.list('a1', { limit: size }) },
        -> { client.sync_sessions.list('a1', { 'limit' => size.to_s }) },
        -> { client.transactions.each_page_for_account('a1', { per_page: size }).to_a },
        -> { client.transactions.bulk(account_ids: ['a1'], per_page: size) },
        -> { client.transactions.search(q: 'x', per_page: size) },
        -> { v1.accounts.list({ per_page: size }) }
      ].each { |call| expect(&call).to raise_error(TesoteSdk::ConfigError, /1 or more/) }
    end
  end
end
