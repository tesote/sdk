require 'support_api'

# What the transport sends again, what it caches, and which answers it refuses.
RSpec.describe TesoteSdk::Transport do
  let(:transport) { client.transport }

  [502, 503, 504].each do |status|
    it "sends a POST once when #{status} comes back" do
      answer_with([status, {}], {})
      expect { transport.request('POST', 'accounts/a1/sync', body: {}, opts: { idempotency_key: 'mine' }) }
        .to raise_error(TesoteSdk::ApiError)
      expect(sent.size).to eq(1)
    end
  end

  [Errno::ECONNRESET, Net::ReadTimeout].each do |failure|
    it "sends a POST once after #{failure}" do
      stub = stub_request(:post, /example\.test/).to_raise(failure).then.to_return(status: 200, body: '{}')
      expect { transport.request('POST', 'accounts/a1/sync', body: {}) }.to raise_error(TesoteSdk::TransportError)
      expect(stub).to have_been_requested.once
    end
  end

  it 'sends nothing by a method it does not know' do
    answer_with({})
    expect { transport.request('PROPPATCH', 'accounts') }.to raise_error(ArgumentError)
    expect(sent).to be_empty
  end

  [0, -1, nil].each do |attempts|
    it "refuses a budget of #{attempts.inspect} attempts" do
      expect { client(max_attempts: attempts) }.to raise_error(TesoteSdk::ConfigError, /max_attempts/)
    end
  end

  {
    'account sync' => ->(v2, opts) { v2.accounts.sync('a1', opts: opts) },
    'sync' => ->(v2, opts) { v2.transactions.sync('a1', opts: opts) },
    'sync from now' => ->(v2, opts) { v2.transactions.sync('a1', cursor: ' now ', opts: opts) },
    'older sync' => ->(v2, opts) { v2.transactions.sync_legacy(account_id: 'a1', opts: opts) }
  }.each do |name, call|
    it "sends an #{name} that moves the position once, whatever the options say" do
      answer_with([503, {}], {})
      expect { call.call(client, { retry_safe: true, idempotency_key: 'mine' }) }
        .to raise_error(TesoteSdk::ServiceUnavailableError)
      expect(sent.size).to eq(1)
      expect(sent.first.headers['Idempotency-Key']).to eq('mine')
    end
  end

  it 'does not repeat a sync from a cursor when the options forbid it' do
    answer_with([503, {}], {})
    expect { client.transactions.sync('a1', cursor: 'c0', opts: { retry_safe: false }) }
      .to raise_error(TesoteSdk::ServiceUnavailableError)
    expect(sent.size).to eq(1)
  end

  [{ cursor: 'now' }, { 'count' => 5 }, { include_running_balance: true }].each do |options|
    it "refuses a sync with #{options} in options" do
      expect { client.transactions.sync('a1', cursor: 'c0', options: options) }
        .to raise_error(TesoteSdk::ConfigError, /#{options.keys.first}/)
      expect { client.transactions.sync_legacy(account_id: 'a1', options: options) }
        .to raise_error(TesoteSdk::ConfigError)
    end
  end

  it 'sends a POST marked retry_safe again' do
    answer_with([503, {}], [504, {}], {})
    transport.request('POST', 'transactions/bulk', body: {}, opts: { retry_safe: true })
    expect(sent.size).to eq(3)
  end

  it 'sends a POST again after 429, which refuses it before acting' do
    answer_with([429, { error_code: 'RATE_LIMIT_EXCEEDED' }], {})
    transport.request('POST', 'accounts/a1/sync', body: {})
    expect(sent.size).to eq(2)
  end

  {
    'QUERY_TIMEOUT' => [503, 'QueryTimeoutError'],
    'SYNC_RATE_LIMIT_EXCEEDED' => [429, 'SyncRateLimitExceededError']
  }.each do |code, (status, error)|
    it "never repeats a request after #{code}" do
      answer_with([status, { error_code: code, retry_after: 3600 }], {})
      expect { transport.request('GET', 'transactions/search') }.to raise_error(TesoteSdk::ApiError) { |e|
        expect(e.class.name).to eq("TesoteSdk::#{error}")
        expect(e.retry_after).to eq(3600)
      }
      expect(sent.size).to eq(1)
    end
  end

  [Net::WriteTimeout, Errno::ETIMEDOUT, Errno::EPIPE, IOError].each do |failure|
    it "raises a typed error for #{failure}" do
      stub_request(:get, /example\.test/).to_raise(failure)
      expect { transport.request('GET', 'accounts') }.to raise_error(TesoteSdk::TransportError)
    end
  end

  it 'raises on a success body that is not JSON, and does not cache it' do
    answer_with('{"accounts":[', { accounts: [] })
    cached = client(cache_backend: TesoteSdk::CacheBackend.new).transport
    opts = { cache: { ttl: 60 } }
    expect { cached.request('GET', 'accounts', opts: opts) }.to raise_error(TesoteSdk::TransportError) { |e|
      expect(e.error_code).to eq('INVALID_RESPONSE')
    }
    expect(cached.request('GET', 'accounts', opts: opts)).to eq('accounts' => [])
  end

  it 'keeps the cache separate per API key and per base URL' do
    keys = []
    shared = TesoteSdk::CacheBackend.new
    allow(shared).to receive(:write).and_wrap_original do |write, key, value, **options|
      keys << key
      write.call(key, value, **options)
    end
    answer_with({ owner: 'first' }, { owner: 'second' }, { owner: 'third' })
    read = lambda do |api_key, base_url = 'https://api.example.test'|
      reader = described_class.new(api_key: api_key, base_url: base_url, version_segment: 'v2', cache_backend: shared)
      reader.request('GET', 'accounts', opts: { cache: { ttl: 60 } })['owner']
    end

    expect(read.call('sk_first_tail')).to eq('first')
    expect(read.call('sk_second_tail')).to eq('second')
    expect(read.call('sk_first_tail', 'https://other.example.test')).to eq('third')
    expect(read.call('sk_first_tail')).to eq('first')
    expect(keys.grep(/tail/)).to be_empty
  end

  it 'sends Content-Type on a mutation without a body' do
    answer_with({}, {})
    transport.request('POST', 'accounts/a1/sync')
    transport.request('DELETE', 'accounts/a1')
    expect(sent.map { |s| s.headers['Content-Type'] }).to all(eq('application/json'))
  end
end
