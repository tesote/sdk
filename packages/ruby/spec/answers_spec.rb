require 'support_api'

# What a whole answer is, and that nothing less is returned or cached.
RSpec.describe 'answers' do
  accounts = { accounts: [], pagination: { total_pages: 0 } }
  list = { transactions: [], pagination: { has_more: false, total_count: 0 } }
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
    'v1 account' => [{ account: { id: 'a1' } }, ->(v1, _) { v1.accounts.get('a1') }],
    'v1 one' => [{ transaction: { id: 't1' } }, ->(v1, _) { v1.transactions.get('t1') }],
    'v2 account' => [{ account: { id: 'a1' } }, ->(_, v2) { v2.accounts.get('a1') }],
    'v2 one' => [{ transaction: { id: 't1' } }, ->(_, v2) { v2.transactions.get('t1') }],
    'sessions' => [{ sessions: [] }, ->(_, v2) { v2.sync_sessions.list('a1') }],
    'bulk' => [{ results: [] }, ->(_, v2) { v2.transactions.bulk(account_ids: ['a1']) }],
    'whoami' => [{ client: { id: 'c1' } }, ->(_, v2) { v2.status.whoami }],
    'sync' => [sync, ->(_, v2) { v2.transactions.sync('a1', cursor: 'c0') }],
    'older sync' => [sync, ->(_, v2) { v2.transactions.sync_legacy(account_id: 'a1') }]
  }.each do |name, (whole, call)|
    it "needs every key, as what it is: #{name}" do
      v1 = client(TesoteSdk::V1::Client)
      wrong = { Array => [nil, {}, false, [nil], [[]]], Hash => [nil, [], false, [{}]] }
      halves = whole.except(:next_cursor).flat_map do |key, value|
        others = wrong.fetch(value.class, [nil]) + (key == :pagination ? [{}] : [])
        [[key, whole.except(key)], *others.map { |other| [key, whole.merge(key => other)] }]
      end
      answer_with(whole, *halves.map(&:last))
      call.call(v1, client)
      halves.map(&:first).each { |key| expect { call.call(v1, client) }.to unreadable(key) }
    end
  end

  [0, -1, '50'].each do |per_page|
    it "to a bulk read need a page size, not #{per_page.inspect}" do
      answer_with({ results: [{ account_id: 'a1', transactions: [], pagination: { per_page: per_page } }] })
      expect { client.transactions.bulk(account_ids: ['a1']) }.to unreadable('per_page')
    end
  end

  %w[text/html text/plain application/json].each do |type|
    it "are told by the body, not by the media type #{type}" do
      stub = stub_request(:get, /example\.test/).to_return(
        { body: '<html>Sign in</html>', headers: { 'Content-Type' => type } },
        { body: accounts.to_json, headers: { 'Content-Type' => type } }
      )
      cached = client(cache_backend: TesoteSdk::CacheBackend.new)
      expect { cached.accounts.list }.to unreadable('not valid JSON')
      2.times { expect(cached.accounts.list.accounts).to eq([]) }
      expect(stub).to have_been_requested.twice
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

  it 'are cached under the key they were asked with, which cannot be changed later' do
    key = +'sk_first'
    transport = TesoteSdk::V2::Client.new(api_key: key, base_url: 'https://api.example.test').transport
    key.replace('sk_second')
    expect(transport.api_key).to eq('sk_first').and be_frozen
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

    { ['60', ''] => 60, [nil, ',"retry_after":60'] => 60, [nil, ',"retry_after":1.5'] => 1.5, ['0.9', ''] => 0.9 }
      .each do |answer, seconds|
      it "of #{answer.compact.first} are waited for in full" do
        limited(*answer)
        transport.request('GET', 'accounts')
        expect(waits).to eq([seconds])
      end
    end

    it 'of 0.9 have it as whole seconds in the error' do
      stub_request(:get, /example\.test/).to_return(status: 503, body: '{}', headers: { 'Retry-After' => '0.9' })
      expect { transport.request('GET', 'accounts') }
        .to raise_error(TesoteSdk::ServiceUnavailableError) { |e| expect(e.retry_after).to eq(1) }
      expect(waits).to eq([0.9, 0.9])
    end
  end
end
