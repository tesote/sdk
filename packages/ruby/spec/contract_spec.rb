require 'support_api'

# Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have them.
RSpec.describe 'API contract' do
  def transaction(id)
    { id: id, status: 'posted',
      data: { amount_cents: 100, currency: 'VES', description_2: 'branch 7' },
      transaction_categories: [],
      counterparty: { name: 'Acme', external_identifier: 'c-1', email: 'a@example.test' } }
  end

  def invalid_argument
    raise_error(TesoteSdk::ConfigError) { |e| expect(e.error_code).to eq('INVALID_ARGUMENT') }
  end

  let(:transactions) { client.transactions }

  describe 'transactions.search' do
    let(:found) do
      { transactions: [transaction('t1')],
        pagination: { page: 3, per_page: 25, total_pages: 9, total_count: 10_000, total_capped: true } }
    end

    it 'sends the names the API reads for account_id, limit and offset' do
      answer_with(found)
      transactions.search(q: 'coffee', account_id: 'a1', limit: 25, offset: 50)
      expect(sent.first.query)
        .to eq('q' => 'coffee', 'tesote_account_id' => 'a1', 'per_page' => '25', 'page' => '3')
    end

    it 'needs no q when another filter is there' do
      answer_with(found)
      transactions.search(external_service_id: 'R1', page: 2)
      expect(sent.first.query).to eq('external_service_id' => 'R1', 'page' => '2')
    end

    it 'returns the pagination and the capped total' do
      answer_with(found)
      result = transactions.search(q: 'coffee')
      expect(result.total).to eq(10_000)
      expect(result.pagination.total_pages).to eq(9)
      expect(result.pagination.total_capped).to be(true)
      expect(result.transactions.first.data.description_2).to eq('branch 7')
      expect(result.transactions.first.counterparty.external_identifier).to eq('c-1')
      expect(result.transactions.first.counterparty.email).to eq('a@example.test')
    end

    [
      { limit: 20, offset: 30 }, { limit: 251 }, { limit: 0 }, { limit: 20, page: 2 },
      { account_id: 'a1', tesote_account_id: 'a2' }, { transactions_after_id: 't1' }, { scope: 'all' }
    ].each do |filters|
      it "raises before sending #{filters}" do
        answer_with(found)
        expect { transactions.search(q: 'x', **filters) }.to invalid_argument
        expect(sent).to be_empty
      end
    end
  end

  describe 'transactions.bulk' do
    def results(rows, per_page)
      { results: [{ account_id: 'a1', total: rows, transactions: Array.new(rows) { |i| transaction("t#{i}") },
                    pagination: { current_page: 1, per_page: per_page, total_pages: 6, total_count: 12 } }] }
    end

    it 'reads results, and has_more is true when the page is full' do
      answer_with(results(2, 2), results(1, 2))
      full, last = Array.new(2) { transactions.bulk(account_ids: ['a1'], per_page: 2).bulk_results.first }
      expect([full.account_id, full.total, full.transactions.size]).to eq(['a1', 2, 2])
      expect(full.pagination.to_h).to include(has_more: true, current_page: 1, total_pages: 6)
      expect(last.pagination.has_more).to be(false)
    end

    it 'sends limit and offset as a page, and takes dates' do
      answer_with(results(0, 10))
      transactions.bulk(account_ids: ['a1'], limit: 10, offset: 10, start_date: '2026-01-01')
      expect(sent.first.json)
        .to eq('account_ids' => ['a1'], 'page' => 2, 'per_page' => 10, 'start_date' => '2026-01-01')
    end

    it 'only reads, so it is sent again after 503' do
      answer_with([503, {}], results(0, 10))
      transactions.bulk(account_ids: ['a1'])
      expect(sent.size).to eq(2)
    end
  end

  it 'raises on an answer without its key' do
    calls = [
      -> { client.transactions.bulk(account_ids: ['a1']) }, -> { client.transactions.get('t1') },
      -> { client.transactions.list_for_account('a1') }, -> { client.accounts.get('a1') },
      -> { client.accounts.list }, -> { client.sync_sessions.list('a1') }
    ]
    answer_with(*Array.new(calls.size) { { id: 'a1', something: [] } })
    calls.each do |call|
      expect { call.call }.to raise_error(TesoteSdk::TransportError) { |e|
        expect(e.error_code).to eq('INVALID_RESPONSE')
      }
    end
  end

  describe 'transactions.sync' do
    let(:empty) do
      { added: [], modified: [], removed: [], next_cursor: nil, has_more: false,
        cursor_used: 'c0', cursor_resolved_from: 'stored' }
    end

    [nil, '', 'now'].each do |cursor|
      it "is sent once with cursor #{cursor.inspect}" do
        answer_with([503, {}], empty)
        expect { transactions.sync('a1', cursor: cursor) }.to raise_error(TesoteSdk::ServiceUnavailableError)
        expect(sent.size).to eq(1)
      end
    end

    it 'is sent again with a cursor of its own' do
      answer_with([503, {}], empty)
      result = transactions.sync('a1', cursor: 'c0')
      expect(sent.size).to eq(2)
      expect([result.cursor_used, result.cursor_resolved_from]).to eq(%w[c0 stored])
    end

    it 'keeps every field of a movement' do
      movement = { transaction_id: 't1', description_2: 'branch 7',
                   intercompany_transfer: { id: 'i1', status: 'paired', direction: 'outgoing' } }
      answer_with(empty.merge(added: [movement]))
      added = transactions.sync('a1', cursor: 'c0').added.first
      expect(added.description_2).to eq('branch 7')
      expect(added.intercompany_transfer.direction).to eq('outgoing')
    end

    it 'legacy: sends the account as tesote_account_id' do
      answer_with(empty)
      transactions.sync_legacy(account_id: 'a1', count: 10)
      expect(sent.first.json).to eq('tesote_account_id' => 'a1', 'count' => 10)
    end

    it 'raises on what the API would ignore or miss' do
      answer_with(empty, empty)
      expect { transactions.sync_legacy(count: 10) }.to invalid_argument
      expect { transactions.sync('a1', options: { include_running_balance: true }) }.to invalid_argument
      expect(sent).to be_empty
    end
  end

  it 'accounts.sync returns the balance sync' do
    answer_with([202, { sync_session_id: 's1', balance_sync: { status: 'started' } }])
    expect(client.accounts.sync('a1').balance_sync.status).to eq('started')
  end

  %i[page per_page scope transactions_after_id].each do |name|
    it "transactions.export raises on #{name}, which the API would ignore" do
      answer_with('csv')
      expect { transactions.export('a1', { name => '1' }) }.to invalid_argument
      expect(sent).to be_empty
    end
  end

  it 'reads single records from their envelope' do
    answer_with(*Array.new(2) { [{ account: { id: 'a1', name: 'Main' } }, { transaction: transaction('t1') }] }.flatten)
    [TesoteSdk::V1::Client, TesoteSdk::V2::Client].each do |klass|
      expect(client(klass).accounts.get('a1').name).to eq('Main')
      expect(client(klass).transactions.get('t1').id).to eq('t1')
    end
  end

  it 'escapes ids in the path' do
    answer_with({ account: { id: 'a1' } })
    client.accounts.get('a/1?x')
    expect(sent.first.uri.request_uri).to eq('/v2/accounts/a%2F1%3Fx')
  end

  describe 'lists' do
    def page(ids, more)
      { total: 3, total_capped: true, transactions: ids.map { |id| transaction(id) },
        pagination: { has_more: more, per_page: 2, after_id: ids.first, before_id: ids.last } }
    end

    it 'go backwards when only transactions_before_id is given' do
      answer_with(page(%w[t4 t3], true), page(%w[t2], false))
      pages = transactions.each_page_for_account('a1', { transactions_before_id: 't5' }).to_a
      expect(pages.flat_map(&:transactions).map(&:id)).to eq(%w[t4 t3 t2])
      expect(sent.last.query).to eq('transactions_before_id' => 't3')
    end

    it 'have the capped flag and the external_service_id filter, and raise on an unknown one' do
      answer_with(page(%w[t1], false))
      expect(transactions.list_for_account('a1', { external_service_id: 'R1' }).total_capped).to be(true)
      expect(sent.first.query).to eq('external_service_id' => 'R1')
      expect { transactions.list_for_account('a1', { 'transaction_date_from' => '2026-01-01' }) }.to invalid_argument
    end
  end

  describe 'sync_sessions' do
    def sessions(count)
      { total: count, sessions: Array.new(count) { { id: 's', status: 'completed', started_at: '2026-04-28' } } }
    end

    it 'list reads sessions and fills the page from the request' do
      answer_with(sessions(2))
      page = client.sync_sessions.list('a1', { limit: 2, offset: 4 })
      expect(page.items.size).to eq(2)
      expect([page.total, page.limit, page.offset, page.has_more]).to eq([2, 2, 4, true])
    end

    it 'each_page goes on until a page is not full, at most 100 a page' do
      answer_with(sessions(2), sessions(1), sessions(100), sessions(1))
      small = client.sync_sessions.each_page('a1', {}, page_size: 2).to_a
      large = client.sync_sessions.each_page('a1', {}, page_size: 500).to_a
      expect([small, large].map { |pages| pages.sum { |p| p.items.size } }).to eq([3, 101])
      expect(sent.map { |s| s.query['offset'] }).to eq(%w[0 2 0 100])
    end

    it 'get has the scores as numbers' do
      answer_with({ id: 's1', performance: { total_duration: 90, complexity_score: '1.5', sync_speed_score: nil } })
      performance = client.sync_sessions.get('a1', 's1').performance
      expect([performance.complexity_score, performance.sync_speed_score]).to eq([1.5, nil])
    end
  end

  it 'raises EndpointRemovedError without a request for what the API no longer has' do
    stub_request(:any, /example\.test/).to_raise('a request was sent')
    orders = client.transaction_orders
    batches = client.batches
    methods = client.payment_methods
    [
      -> { orders.list('a1', { status: 'draft' }) }, -> { orders.get('a1', 'o1') },
      -> { orders.create('a1', order: { amount: '1' }) }, -> { orders.submit('a1', 'o1', token: '1') },
      -> { orders.cancel('a1', 'o1') },
      -> { batches.create('a1', orders: [{}]) }, -> { batches.get('a1', 'b1') },
      -> { batches.approve('a1', 'b1') }, -> { batches.submit('a1', 'b1') }, -> { batches.cancel('a1', 'b1') },
      -> { methods.list }, -> { methods.get('p1') }, -> { methods.create(payment_method: { currency: 'USD' }) },
      -> { methods.update('p1', payment_method: { label: 'x' }) }, -> { methods.delete('p1') }
    ].each do |call|
      expect { call.call }.to raise_error(TesoteSdk::EndpointRemovedError) { |e|
        expect(e.error_code).to eq('ENDPOINT_REMOVED')
      }
    end
  end
end
