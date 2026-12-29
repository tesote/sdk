require 'support_api'

# What version 0.2.0 took, the SDK still takes.
RSpec.describe 'compatibility' do
  models = TesoteSdk::Models

  describe models::SearchResult do
    [{ transactions: [{ id: 't1' }], total: 4 }, { 'transactions' => [{ 'id' => 't1' }], 'total' => 4 }].each do |hash|
      it "takes a total without pagination: #{hash}" do
        result = described_class.from_hash(hash)
        expect(result.transactions.map(&:id)).to eq(['t1'])
        expect([result.total, result.pagination]).to eq([4, nil])
      end
    end

    it 'has the helpers of every model' do
      expect(described_class.from_hash(nil)).to be_nil
      expect(described_class.from_array(nil)).to eq([])
      result = described_class.new(transactions: [], total: 0)
      expect(described_class.from_array([result])).to eq([result])
    end
  end

  describe models::BulkResult do
    [{ bulk_results: [{ account_id: 'a1' }] }, { 'bulk_results' => [{ 'account_id' => 'a1' }] },
     { results: [{ account_id: 'a1' }] }].each do |hash|
      it "takes #{hash}" do
        account = described_class.from_hash(hash).bulk_results.first
        expect([account.account_id, account.transactions, account.pagination]).to eq(['a1', [], nil])
      end
    end

    it 'has the helpers of every model' do
      expect(described_class.from_hash(nil)).to be_nil
      expect(described_class.from_array([{ bulk_results: [] }]).map(&:bulk_results)).to eq([[]])
      expect(models::BulkAccountResult.from_hash(nil)).to be_nil
    end

    it 'keeps a has_more that was given' do
      account = models::BulkAccountResult.from_hash(transactions: [], pagination: { has_more: true, per_page: 5 })
      expect(account.pagination.has_more).to be(true)
    end
  end

  describe 'the filters of a search' do
    it 'are taken by text names too' do
      answer_with({ transactions: [], pagination: { total_count: 0 } })
      client.transactions.search(**{ 'q' => 'coffee', 'account_id' => 'a1' })
      expect(sent.first.query).to eq('q' => 'coffee', 'tesote_account_id' => 'a1')
    end

    it 'cannot name two accounts' do
      expect { client.transactions.search(**{ 'account_id' => 'a1', tesote_account_id: 'a2' }) }
        .to raise_error(TesoteSdk::ConfigError)
    end
  end

  %w[FORBIDDEN_ACCOUNT_SCOPE FORBIDDEN_ACTION_SCOPE].each do |code|
    it "raises an ApiError for #{code}" do
      answer_with([403, { error_code: code }])
      expect { client.accounts.list }.to raise_error(TesoteSdk::ApiError)
    end
  end
end
