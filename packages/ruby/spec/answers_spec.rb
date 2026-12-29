require 'support_api'

# What a whole answer is, and that nothing less is returned or cached.
RSpec.describe 'answers' do
  accounts = { accounts: [], pagination: {} }
  list = { transactions: [], pagination: {} }
  sync = { added: [], modified: [], removed: [], next_cursor: nil, has_more: false }

  def unreadable(key = nil)
    raise_error(TesoteSdk::TransportError, /#{key}/) { |e| expect(e.error_code).to eq('INVALID_RESPONSE') }
  end

  {
    'v1 accounts' => [accounts, ->(v1, _) { v1.accounts.list }],
    'v1 list' => [list, ->(v1, _) { v1.transactions.list_for_account('a1') }],
    'v1 list of the accounts client' => [list, ->(v1, _) { v1.accounts.list_transactions('a1') }],
    'v2 accounts' => [accounts, ->(_, v2) { v2.accounts.list }],
    'v2 list' => [list, ->(_, v2) { v2.transactions.list_for_account('a1') }],
    'search' => [list, ->(_, v2) { v2.transactions.search(q: 'x') }],
    'sync' => [sync, ->(_, v2) { v2.transactions.sync('a1', cursor: 'c0') }],
    'older sync' => [sync, ->(_, v2) { v2.transactions.sync_legacy(account_id: 'a1') }]
  }.each do |name, (whole, call)|
    it "needs every key: #{name}" do
      keys = whole.keys - [:next_cursor]
      halves = keys.flat_map { |key| [whole.except(key), whole.merge(key => nil)] }
      answer_with(whole, *halves)
      v1 = client(TesoteSdk::V1::Client)
      call.call(v1, client)
      keys.flat_map { |key| [key, key] }.each { |key| expect { call.call(v1, client) }.to unreadable(key) }
    end
  end

  whole = { account_id: 'a0', transactions: [], pagination: { per_page: 50 } }
  { account_id: whole.except(:account_id), transactions: whole.except(:transactions),
    pagination: whole.except(:pagination), per_page: whole.merge(pagination: {}) }.each do |key, half|
    it "needs the #{key} of every account of a bulk read" do
      answer_with({ results: [whole, half] })
      expect { client.transactions.bulk(account_ids: %w[a0 a1]) }.to unreadable(key)
    end
  end

  it 'are cached only when whole' do
    answer_with({}, accounts.merge(accounts: [{ id: 'a1' }]))
    cached = client(cache_backend: TesoteSdk::CacheBackend.new)
    expect { cached.accounts.list }.to unreadable
    expect(Array.new(2) { cached.accounts.list.accounts.size }).to eq([1, 1])
    expect(sent.size).to eq(2)
  end

  it 'are not read from an entry that is not whole' do
    answer_with({}, accounts)
    cached = client(cache_backend: TesoteSdk::CacheBackend.new)
    cached.transport.request('GET', 'accounts', opts: { cache: { ttl: 60 } })
    expect(cached.accounts.list.accounts).to eq([])
    expect(sent.size).to eq(2)
  end

  it 'to a mutation clear the cache, also when they cannot be read' do
    answer_with({ n: 1 }, '{"message":', { n: 2 })
    transport = client(cache_backend: TesoteSdk::CacheBackend.new).transport
    read = -> { transport.request('GET', 'accounts/a1', opts: { cache: { ttl: 60 } }) }
    read.call
    expect { transport.request('POST', 'accounts/a1/sync', body: {}) }.to unreadable
    expect(read.call).to eq('n' => 2)
  end

  it 'are cached per credential that was sent' do
    stub_request(:get, /example\.test/).to_return { |r| { body: { owner: r.headers['Authorization'] }.to_json } }
    transport = client(cache_backend: TesoteSdk::CacheBackend.new).transport
    [
      [nil, 'Bearer sk_test'],
      [{ 'Authorization' => 'Bearer sk_first' }, 'Bearer sk_first'],
      [{ authorization: 'Bearer sk_second' }, 'Bearer sk_second'],
      [{ 'AUTHORIZATION' => 'Bearer sk_first' }, 'Bearer sk_first'],
      [nil, 'Bearer sk_test']
    ].each do |headers, owner|
      opts = { cache: { ttl: 60 }, extra_headers: headers }
      expect(transport.request('GET', 'accounts', opts: opts)).to eq('owner' => owner)
    end
  end

  describe 'transactions.search' do
    [{}, { page: 2, per_page: 10 }, { limit: 10, offset: 10 }, { q: '' },
     { start_date: '2026-01-01', end_date: '2026-01-31' }].each do |filters|
      it "raises before sending #{filters} alone" do
        answer_with(list)
        expect { client.transactions.search(**filters) }.to raise_error(ArgumentError)
        expect(sent).to be_empty
      end
    end

    [{ account_id: 'a1' }, { status: 'posted' }].each do |filters|
      it "takes #{filters} alone" do
        answer_with(list)
        client.transactions.search(**filters)
        expect(sent.size).to eq(1)
      end
    end
  end

  describe 'with a Retry-After' do
    let(:waits) { [] }
    let(:transport) { client(sleeper: waits.method(:<<)).transport }

    def limited(header, more)
      stub_request(:get, /example\.test/).to_return(
        { status: 429, body: %({"error_code":"RATE_LIMIT_EXCEEDED"#{more}}), headers: { 'Retry-After' => header }.compact },
        { body: '{}' }
      )
    end

    [['61', ''], ['99999999999999999999', ''], [nil, ',"retry_after":3600'], [nil, ',"retry_after":1e999']].each do |header, more|
      it "of #{header || more} raise at once" do
        stub = limited(header, more)
        expect { transport.request('GET', 'accounts') }.to raise_error(TesoteSdk::RateLimitExceededError) { |e|
          expect(e.retry_after).to be > 60
        }
        expect(stub).to have_been_requested.once
        expect(waits).to be_empty
      end
    end

    { ['60', ''] => 60, [nil, ',"retry_after":60'] => 60, [nil, ',"retry_after":1.5'] => 2 }
      .each do |answer, seconds|
      it "of #{answer.compact.first} are waited for in full" do
        limited(*answer)
        transport.request('GET', 'accounts')
        expect(waits).to eq([seconds])
      end
    end
  end
end
