<?php

declare(strict_types=1);

namespace Tesote\Sdk\Tests\V2;

use PHPUnit\Framework\Attributes\DataProvider;
use Tesote\Sdk\Errors\ApiException;
use Tesote\Sdk\Errors\ConfigException;
use Tesote\Sdk\Errors\EndpointRemovedException;
use Tesote\Sdk\Errors\TransportException;
use Tesote\Sdk\Tests\Support\TestCaseBase;
use Tesote\Sdk\V1\Client as V1Client;
use Tesote\Sdk\V2\Client;

/** Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have them. */
final class ContractTest extends TestCaseBase
{
    private const EMPTY_SYNC = [
        'added' => [], 'modified' => [], 'removed' => [], 'next_cursor' => null, 'has_more' => false,
        'cursor_used' => 'c0', 'cursor_resolved_from' => 'stored',
    ];

    private function client(): Client
    {
        return new Client(['transport' => $this->makeTransport()]);
    }

    /**
     * @return array<string, mixed>
     */
    private static function transaction(string $id): array
    {
        return [
            'id' => $id,
            'status' => 'posted',
            'data' => ['amount_cents' => 100, 'currency' => 'VES', 'description_2' => 'branch 7'],
            'transaction_categories' => [],
            'counterparty' => ['name' => 'Acme', 'external_identifier' => 'c-1', 'email' => 'a@example.test'],
        ];
    }

    /**
     * @return array<int|string, mixed>
     */
    private function lastQuery(): array
    {
        parse_str((string) parse_url($this->lastUrl(), PHP_URL_QUERY), $query);
        return $query;
    }

    private function enqueueSearch(): void
    {
        $this->enqueueOk([
            'transactions' => [self::transaction('t1')],
            'pagination' => [
                'page' => 3, 'per_page' => 25, 'total_pages' => 9, 'total_count' => 10000, 'total_capped' => true,
            ],
        ]);
    }

    public function testSearchSendsTheNamesTheApiReads(): void
    {
        $this->enqueueSearch();
        $this->client()->transactions->search(['q' => 'coffee', 'account_id' => 'a1', 'limit' => 25, 'offset' => 50]);
        self::assertEqualsCanonicalizing(
            ['q' => 'coffee', 'tesote_account_id' => 'a1', 'per_page' => '25', 'page' => '3'],
            $this->lastQuery(),
        );
        self::assertArrayHasKey('tesote_account_id', $this->lastQuery());
    }

    public function testSearchReturnsThePaginationAndEveryField(): void
    {
        $this->enqueueSearch();
        $result = $this->client()->transactions->search(['external_service_id' => 'R1']);
        self::assertSame(['external_service_id' => 'R1'], $this->lastQuery());
        self::assertSame(10000, $result->total);
        self::assertSame(9, $result->pagination?->totalPages);
        self::assertTrue($result->pagination->totalCapped);
        self::assertSame('branch 7', $result->transactions[0]->data->description2);
        self::assertSame('c-1', $result->transactions[0]->counterparty?->externalIdentifier);
        self::assertSame('a@example.test', $result->transactions[0]->counterparty->email);
    }

    /**
     * @return iterable<string, array{array<string, mixed>}>
     */
    public static function searchesTheApiWouldMisread(): iterable
    {
        yield 'offset between pages' => [['limit' => 20, 'offset' => 30]];
        yield 'limit over the page' => [['limit' => 251]];
        yield 'limit zero' => [['limit' => 0]];
        yield 'both pairs' => [['limit' => 20, 'page' => 2]];
        yield 'two accounts' => [['account_id' => 'a1', 'tesote_account_id' => 'a2']];
        yield 'cursor' => [['transactions_after_id' => 't1']];
        yield 'scope' => [['scope' => 'all']];
    }

    /**
     * @param array<string, mixed> $query
     */
    #[DataProvider('searchesTheApiWouldMisread')]
    public function testSearchRaisesBeforeSending(array $query): void
    {
        $this->enqueueSearch();
        try {
            $this->client()->transactions->search(['q' => 'x'] + $query);
            self::fail('expected ConfigException');
        } catch (ConfigException) {
            self::assertSame([], $this->curl->calls);
        }
    }

    public function testBulkReadsResults(): void
    {
        foreach ([2 => true, 1 => false] as $rows => $hasMore) {
            $this->enqueueOk(['results' => [[
                'account_id' => 'a1',
                'total' => $rows,
                'transactions' => array_fill(0, $rows, self::transaction('t1')),
                'pagination' => ['current_page' => 1, 'per_page' => 2, 'total_pages' => 6, 'total_count' => 12],
            ]]]);
            $bulk = $this->client()->transactions->bulk(['account_ids' => ['a1'], 'per_page' => 2]);
            self::assertCount(1, $bulk->bulkResults);
            $result = $bulk->bulkResults[0];
            self::assertCount($rows, $result->transactions);
            self::assertSame($rows, $result->total);
            self::assertSame($hasMore, $result->pagination->hasMore);
            self::assertSame(6, $result->pagination->totalPages);
        }
    }

    public function testBulkSendsLimitAndOffsetAsAPageAndIsSentAgain(): void
    {
        $this->enqueueError(503, []);
        $this->enqueueOk(['results' => []]);
        $this->client()->transactions->bulk([
            'account_ids' => ['a1'], 'limit' => 10, 'offset' => 10, 'start_date' => '2026-01-01',
        ]);
        self::assertCount(2, $this->curl->calls);
        self::assertEquals(
            ['account_ids' => ['a1'], 'page' => 2, 'per_page' => 10, 'start_date' => '2026-01-01'],
            json_decode($this->lastBody() ?? '', true),
        );
    }

    public function testSyncIsSentAgainOnlyWithItsOwnCursor(): void
    {
        foreach (['none' => [], 'null' => ['cursor' => null], 'empty' => ['cursor' => ''], 'now' => ['cursor' => 'now']] as $name => $body) {
            $this->setUp();
            $this->enqueueError(503, []);
            $this->enqueueOk(self::EMPTY_SYNC);
            try {
                $this->client()->accounts->syncTransactions('a1', $body);
                self::fail("cursor $name was sent twice");
            } catch (ApiException) {
                self::assertCount(1, $this->curl->calls, "cursor $name");
            }
        }
        $this->setUp();
        $this->enqueueError(503, []);
        $this->enqueueOk(self::EMPTY_SYNC);
        $result = $this->client()->accounts->syncTransactions('a1', ['cursor' => 'c0']);
        self::assertCount(2, $this->curl->calls);
        self::assertSame(['c0', 'stored'], [$result->cursorUsed, $result->cursorResolvedFrom]);
    }

    public function testSyncKeepsEveryField(): void
    {
        $this->enqueueOk(['added' => [[
            'transaction_id' => 't1',
            'description_2' => 'branch 7',
            'intercompany_transfer' => ['id' => 'i1', 'status' => 'paired', 'direction' => 'outgoing'],
        ]]] + self::EMPTY_SYNC);
        $added = $this->client()->accounts->syncTransactions('a1', ['cursor' => 'c0'])->added[0];
        self::assertSame('branch 7', $added->description2);
        self::assertSame('outgoing', $added->intercompanyTransfer?->direction);

        $this->enqueueOk(['sync_session_id' => 's1', 'balance_sync' => ['status' => 'started']], 202);
        self::assertSame('started', $this->client()->accounts->sync('a1')->balanceSync?->status);
    }

    public function testLegacySyncSendsTheAccount(): void
    {
        $this->enqueueOk(self::EMPTY_SYNC);
        $this->client()->transactions->sync(['account_id' => 'a1', 'count' => 10]);
        self::assertEquals(['tesote_account_id' => 'a1', 'count' => 10], json_decode($this->lastBody() ?? '', true));
    }

    public function testRaisesOnWhatTheApiWouldIgnoreOrMiss(): void
    {
        $client = $this->client();
        $calls = [
            'legacy sync without an account' => fn () => $client->transactions->sync(['count' => 10]),
            'running balance' => fn () => $client->accounts->syncTransactions('a1', ['options' => ['include_running_balance' => true]]),
            'export page' => fn () => $client->accounts->exportTransactions('a1', ['page' => 2]),
            'export scope' => fn () => $client->accounts->exportTransactions('a1', ['scope' => 'all']),
            'unknown filter' => fn () => $client->accounts->listTransactions('a1', ['date_from' => '2026-01-01']),
            'empty id' => fn () => $client->accounts->get(''),
        ];
        foreach ($calls as $name => $call) {
            try {
                $call();
                self::fail("expected ConfigException for $name");
            } catch (ConfigException) {
                self::assertSame([], $this->curl->calls, $name);
            }
        }
    }

    public function testSingleRecordsAreReadFromTheirEnvelope(): void
    {
        foreach ([new V1Client(['transport' => $this->makeTransport()]), $this->client()] as $client) {
            $this->enqueueOk(['account' => ['id' => 'a1', 'name' => 'Main']]);
            $this->enqueueOk(['transaction' => self::transaction('t1')]);
            self::assertSame('Main', $client->accounts->get('a1')->name);
            self::assertSame('t1', $client->transactions->get('t1')->id);
        }
    }

    public function testAnAnswerWithoutItsKeyRaises(): void
    {
        $client = $this->client();
        foreach ([
            fn () => $client->transactions->bulk(['account_ids' => ['a1']]),
            fn () => $client->transactions->get('t1'),
            fn () => $client->accounts->listTransactions('a1'),
            fn () => $client->accounts->get('a1'),
            fn () => $client->accounts->list(),
            fn () => $client->syncSessions->listForAccount('a1'),
        ] as $call) {
            $this->enqueueOk(['id' => 'a1', 'something' => []]);
            try {
                $call();
                self::fail('expected TransportException');
            } catch (TransportException $e) {
                self::assertSame('INVALID_RESPONSE', $e->errorCode);
            }
        }
    }

    public function testSyncSessionsReadsSessions(): void
    {
        $this->enqueueOk(['total' => 2, 'sessions' => [
            ['id' => 's1'],
            ['id' => 's2', 'performance' => ['total_duration' => 90, 'complexity_score' => '1.5', 'sync_speed_score' => null]],
        ]]);
        $page = $this->client()->syncSessions->listForAccount('a1', ['limit' => 2, 'offset' => 4]);
        self::assertCount(2, $page->syncSessions);
        self::assertSame([2, 2, 4, true], [$page->total, $page->limit, $page->offset, $page->hasMore]);
        self::assertSame(
            ['total_duration' => 90.0, 'complexity_score' => 1.5, 'sync_speed_score' => null],
            $page->syncSessions[1]->performance,
        );
    }

    public function testListKeepsTheCappedFlag(): void
    {
        $page = ['transactions' => [], 'pagination' => ['has_more' => false]];
        $this->enqueueOk(['total' => 10000, 'total_capped' => true] + $page);
        self::assertTrue($this->client()->accounts->listTransactions('a1')->totalCapped);
    }

    public function testExportSendsBomAsAWord(): void
    {
        $this->enqueueRaw('id');
        $this->client()->accounts->exportTransactions('a1', ['bom' => true, 'external_service_id' => 'R1']);
        self::assertSame(['bom' => 'true', 'external_service_id' => 'R1'], $this->lastQuery());
    }

    public function testRemovedEndpointsRaiseWithoutARequest(): void
    {
        $client = $this->client();
        foreach ([
            fn () => $client->transactionOrders->listForAccount('a1'),
            fn () => $client->transactionOrders->get('a1', 'o1'),
            fn () => $client->transactionOrders->create('a1', ['amount' => '1.00', 'currency' => 'VES', 'description' => 'x']),
            fn () => $client->transactionOrders->submit('a1', 'o1'),
            fn () => $client->transactionOrders->cancel('a1', 'o1'),
            fn () => $client->batches->create('a1', []),
            fn () => $client->batches->get('a1', 'b1'),
            fn () => $client->batches->approve('a1', 'b1'),
            fn () => $client->batches->submit('a1', 'b1'),
            fn () => $client->batches->cancel('a1', 'b1'),
            fn () => $client->paymentMethods->list(),
            fn () => $client->paymentMethods->get('p1'),
            fn () => $client->paymentMethods->create(['method_type' => 'x', 'currency' => 'VES', 'details' => []]),
            fn () => $client->paymentMethods->update('p1', []),
            fn () => $client->paymentMethods->delete('p1'),
        ] as $call) {
            try {
                $call();
                self::fail('expected EndpointRemovedException');
            } catch (EndpointRemovedException) {
                self::assertSame([], $this->curl->calls);
            }
        }
    }
}
