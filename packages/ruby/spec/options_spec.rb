require 'support_api'

# Every option of every method reaches the wire under its name, and nothing else does.
RSpec.describe 'options' do
  parameters = TesoteSdk::Operations::PARAMETERS
  # Each parameter with its own name as the value, and a number for the size of a page.
  value = ->(name) { %w[per_page limit].include?(name) ? 7 : name }
  all = ->(operation) { parameters.fetch(operation).to_h { |name| [name.to_sym, value.call(name)] } }

  calls = {
    'GET /v1/accounts' => ->(v1, _, given) { v1.accounts.list(given) },
    'GET /v1/accounts/{account_id}/transactions' => ->(v1, _, given) { v1.accounts.list_transactions('a1', given) },
    'GET /v2/accounts' => ->(_, v2, given) { v2.accounts.list(given) },
    'GET /v2/accounts/{account_id}/transactions' =>
      ->(_, v2, given) { v2.transactions.list_for_account('a1', given) },
    'GET /v2/accounts/{account_id}/transactions/export' =>
      ->(_, v2, given) { v2.transactions.export('a1', given) },
    'POST /v2/accounts/{account_id}/transactions/sync' =>
      ->(_, v2, given) { v2.transactions.sync('a1', **given) },
    'GET /v2/accounts/{account_id}/sync_sessions' => ->(_, v2, given) { v2.sync_sessions.list('a1', given) },
    'POST /v2/transactions/sync' => lambda { |_, v2, given|
      v2.transactions.sync_legacy(account_id: given.delete(:tesote_account_id), **given)
    },
    'POST /v2/transactions/bulk' => ->(_, v2, given) { v2.transactions.bulk(**given) },
    'GET /v2/transactions/search' => lambda { |_, v2, given|
      v2.transactions.search(account_id: given.delete(:tesote_account_id), **given)
    }
  }

  before do
    lists = %w[accounts transactions sessions results added modified removed].to_h { |key| [key, []] }
    answer_with(lists.merge(pagination: { has_more: false, total_pages: 0, total_count: 0 }, has_more: false))
  end

  parameters.reject { |_, names| names.empty? }.each do |operation, names|
    it "are sent under their names: #{operation}" do
      calls.fetch(operation).call(client(TesoteSdk::V1::Client), client, all.call(operation))
      wire = operation.start_with?('GET') ? sent.first.query : sent.first.json
      expect(wire.transform_values(&:to_s)).to eq(names.to_h { |name| [name, value.call(name).to_s] })
    end
  end

  # The names a method has are the ones above, so an option that is added needs its place here.
  {
    sync: %i[account_id count cursor options opts],
    sync_legacy: %i[account_id count cursor options opts],
    bulk: %i[account_ids page per_page limit offset start_date end_date opts]
  }.each do |method, names|
    it "of transactions.#{method} are all known" do
      expect(client.transactions.method(method).parameters.map(&:last)).to eq(names)
    end
  end

  it 'idempotency_key is sent as a header' do
    answer_with(sync_session_id: 's1')
    client.accounts.sync('a1', opts: { idempotency_key: 'mine' })
    expect(sent.first.headers['Idempotency-Key']).to eq('mine')
  end
end
