<?php

declare(strict_types=1);

namespace Tesote\Sdk\Tests;

use Closure;
use PHPUnit\Framework\Attributes\DataProvider;
use Tesote\Sdk\Cache\InMemoryCache;
use Tesote\Sdk\Errors\RateLimitExceededException;
use Tesote\Sdk\Errors\ServiceUnavailableException;
use Tesote\Sdk\Errors\TransportException;
use Tesote\Sdk\Http\CurlInterface;
use Tesote\Sdk\Http\CurlResult;
use Tesote\Sdk\Tests\Support\TestCaseBase;
use Tesote\Sdk\V1\Client as V1Client;
use Tesote\Sdk\V2\Client;

/** What a whole answer is, and that nothing less is returned or cached. */
final class AnswersTest extends TestCaseBase
{
    private const ACCOUNTS = ['accounts' => [], 'pagination' => ['total_pages' => 1]];
    private const TRANSACTIONS = ['transactions' => [], 'pagination' => ['total_count' => 0, 'has_more' => false]];
    private const SYNC = ['added' => [], 'modified' => [], 'removed' => [], 'next_cursor' => null, 'has_more' => false];

    /**
     * @return iterable<string, array{array<string, mixed>, Closure(V1Client, Client): mixed}>
     */
    public static function reads(): iterable
    {
        yield 'v1 accounts' => [self::ACCOUNTS, static fn (V1Client $v1): mixed => $v1->accounts->list()];
        yield 'v1 list' => [
            self::TRANSACTIONS,
            static fn (V1Client $v1): mixed => $v1->accounts->listTransactions('a1'),
        ];
        yield 'v2 accounts' => [self::ACCOUNTS, static fn ($_, Client $v2): mixed => $v2->accounts->list()];
        yield 'v2 list' => [
            self::TRANSACTIONS,
            static fn ($_, Client $v2): mixed => $v2->accounts->listTransactions('a1'),
        ];
        yield 'search' => [
            self::TRANSACTIONS,
            static fn ($_, Client $v2): mixed => $v2->transactions->search(['account_id' => 'a1']),
        ];
        $account = ['account' => ['id' => 'a1']];
        $transaction = ['transaction' => ['id' => 't1']];
        yield 'v1 account' => [$account, static fn (V1Client $v1): mixed => $v1->accounts->get('a1')];
        yield 'v1 one' => [$transaction, static fn (V1Client $v1): mixed => $v1->transactions->get('t1')];
        yield 'v2 account' => [$account, static fn ($_, Client $v2): mixed => $v2->accounts->get('a1')];
        yield 'v2 one' => [$transaction, static fn ($_, Client $v2): mixed => $v2->transactions->get('t1')];
        yield 'whoami' => [
            ['client' => ['id' => 'c1']],
            static fn ($_, Client $v2): mixed => $v2->status->whoami(),
        ];
        yield 'sessions' => [
            ['sessions' => []],
            static fn ($_, Client $v2): mixed => $v2->syncSessions->listForAccount('a1'),
        ];
        yield 'bulk' => [
            ['results' => []],
            static fn ($_, Client $v2): mixed => $v2->transactions->bulk(['account_ids' => ['a1']]),
        ];
        yield 'sync' => [
            self::SYNC,
            static fn ($_, Client $v2): mixed => $v2->accounts->syncTransactions('a1', ['cursor' => 'c0']),
        ];
        yield 'older sync' => [
            self::SYNC,
            static fn ($_, Client $v2): mixed => $v2->transactions->sync(['account_id' => 'a1']),
        ];
    }

    /**
     * @param array<string, mixed>              $whole
     * @param Closure(V1Client, Client): mixed $call
     */
    #[DataProvider('reads')]
    public function testHalfAnAnswerIsAnError(array $whole, Closure $call): void
    {
        $transport = $this->makeTransport();
        $clients = [new V1Client(['transport' => $transport]), new Client(['transport' => $transport])];
        $this->enqueueOk($whole);
        $call(...$clients);
        foreach (array_diff(array_keys($whole), ['next_cursor']) as $key) {
            $wrong = match (true) {
                $whole[$key] === false => [null],
                $whole[$key] === [] => [null, new \stdClass(), false, [null], [[]]],
                default => [null, [], false, [new \stdClass()]],
            };
            $wrong = $key === 'pagination' ? [...$wrong, new \stdClass()] : $wrong;
            $halves = array_map(static fn (mixed $value): array => [$key => $value] + $whole, $wrong);
            foreach ([array_diff_key($whole, [$key => 0]), ...$halves] as $half) {
                $this->enqueueOk($half);
                $this->assertUnreadable($key, static fn (): mixed => $call(...$clients));
            }
        }
    }

    public function testABulkReadNeedsEveryKeyOfEveryAccount(): void
    {
        $entry = ['account_id' => 'a0', 'transactions' => [], 'pagination' => ['per_page' => 50]];
        $client = new Client(['transport' => $this->makeTransport()]);
        $halves = ['per_page' => ['pagination' => ['page' => 1]] + $entry];
        foreach (array_keys($entry) as $key) {
            $halves[$key] = array_diff_key($entry, [$key => 0]);
        }
        foreach ($halves as $key => $half) {
            $this->enqueueOk(['results' => [$entry, $half]]);
            $bulk = static fn (): mixed => $client->transactions->bulk(['account_ids' => ['a0', 'a1']]);
            $this->assertUnreadable($key, $bulk);
        }
    }

    public function testABulkReadNeedsAPageSizeToTellAFullPage(): void
    {
        $client = new Client(['transport' => $this->makeTransport()]);
        foreach ([0, -1, '50', true] as $size) {
            $entry = ['account_id' => 'a1', 'transactions' => [], 'pagination' => ['per_page' => $size]];
            $this->enqueueOk(['results' => [$entry]]);
            $bulk = static fn (): mixed => $client->transactions->bulk(['account_ids' => ['a1']]);
            $this->assertUnreadable('per_page', $bulk);
        }
    }

    public function testTheBodyAndNotTheMediaTypeMakesAnAnswer(): void
    {
        foreach (['text/html', 'text/plain', 'application/json'] as $type) {
            $this->setUp();
            $client = new Client(['transport' => $this->makeTransport(['cache' => new InMemoryCache()])]);
            $this->enqueueRaw('<html>Sign in</html>', headers: ['content-type' => $type]);
            $this->enqueueOk(self::ACCOUNTS, headers: ['content-type' => $type]);
            $this->assertUnreadable('not JSON', static fn (): mixed => $client->accounts->list());
            foreach (['asked', 'cached'] as $_) {
                self::assertCount(0, $client->accounts->list()->accounts);
            }
            self::assertCount(2, $this->curl->calls);
        }
    }

    public function testOnlyAWholeAnswerIsCached(): void
    {
        $client = new Client(['transport' => $this->makeTransport(['cache' => new InMemoryCache()])]);
        $this->enqueueOk([]);
        $this->enqueueOk(['accounts' => [['id' => 'a1']]] + self::ACCOUNTS);
        $this->assertUnreadable('accounts', static fn (): mixed => $client->accounts->list());
        self::assertCount(1, $client->accounts->list()->accounts);
        self::assertCount(1, $client->accounts->list()->accounts);
        self::assertCount(2, $this->curl->calls);
    }

    public function testAnEntryThatIsNoWholeAnswerIsNotUsed(): void
    {
        $transport = $this->makeTransport(['cache' => new InMemoryCache()]);
        $this->enqueueOk([]);
        $this->enqueueOk(self::ACCOUNTS);
        $transport->request('GET', '/v2/accounts', opts: ['cacheTtl' => 60]);
        self::assertSame([], (new Client(['transport' => $transport]))->accounts->list()->accounts);
        self::assertCount(2, $this->curl->calls);
    }

    public function testAMutationInvalidatesTheCacheAlsoWhenItsAnswerCannotBeRead(): void
    {
        $transport = $this->makeTransport(['cache' => new InMemoryCache()]);
        $read = static fn (): ?array => $transport->request('GET', '/v2/accounts/a1', opts: ['cacheTtl' => 60]);
        $this->enqueueOk(['n' => 1]);
        $this->enqueueRaw('{"message":');
        $this->enqueueOk(['n' => 2]);
        $read();
        $this->assertUnreadable('', static fn (): mixed => $transport->request('DELETE', '/v2/accounts/a1'));
        self::assertSame(['n' => 2], $read());
    }

    public function testCacheIsSeparatePerCredentialSent(): void
    {
        $echo = new class () implements CurlInterface {
            public function execute(array $options): CurlResult
            {
                $sent = preg_grep('/^authorization:/i', $options[CURLOPT_HTTPHEADER]);
                return new CurlResult(200, (string) json_encode(['sent' => array_values((array) $sent)]), [], 0, '');
            }
        };
        $transport = $this->makeTransport(['apiKey' => 'sk_own', 'curl' => $echo, 'cache' => new InMemoryCache()]);
        foreach (
            [
                [[], 'sk_own'],
                [['Authorization' => 'Bearer sk_first'], 'sk_first'],
                [['authorization' => 'Bearer sk_second'], 'sk_second'],
                [['AUTHORIZATION' => 'Bearer sk_first'], 'sk_first'],
                [[], 'sk_own'],
            ] as [$headers, $key]
        ) {
            $opts = ['cacheTtl' => 60, 'headers' => $headers];
            self::assertSame(
                ['sent' => ["Authorization: Bearer $key"]],
                $transport->request('GET', '/v2/accounts', opts: $opts),
            );
        }
    }

    /**
     * @return iterable<string, array{?string, string, int|float|null}> header, body, seconds waited or null for none
     */
    public static function retryAfters(): iterable
    {
        yield 'a rate-limit window' => ['60', '', 60];
        yield 'part of a second' => [null, ',"retry_after":1.5', 1.5];
        yield 'less than a second' => ['0.9', '', 0.9];
        yield 'longer' => ['61', '', null];
        yield 'longer, in the body' => [null, ',"retry_after":3600', null];
        yield 'longer than any int' => ['99999999999999999999', '', null];
        yield 'longer than any float' => [null, ',"retry_after":1e999', null];
    }

    #[DataProvider('retryAfters')]
    public function testALongRetryAfterIsNotWaitedFor(?string $header, string $more, int|float|null $seconds): void
    {
        $waits = [];
        $sleeper = static function (int $milliseconds) use (&$waits): void {
            $waits[] = $milliseconds;
        };
        $headers = $header === null ? [] : ['retry-after' => $header];
        $this->curl->enqueue(
            new CurlResult(429, '{"error_code":"RATE_LIMIT_EXCEEDED"' . $more . '}', $headers, 0, ''),
        );
        $this->enqueueOk([]);
        $error = null;
        try {
            $this->makeTransport(['sleeper' => $sleeper])->request('GET', '/v2/accounts');
        } catch (RateLimitExceededException $e) {
            $error = $e;
        }
        self::assertSame($seconds === null ? [] : [(int) ($seconds * 1000)], $waits);
        self::assertSame($seconds === null, $error !== null);
        self::assertGreaterThan(60, $error === null ? PHP_INT_MAX : $error->retryAfter);
    }

    public function testRetryAfterOfAnExceptionIsWholeSeconds(): void
    {
        $this->enqueueError(503, [], ['retry-after' => '0.9']);
        try {
            $this->makeTransport(['maxAttempts' => 1])->request('GET', '/v2/accounts');
            self::fail('expected an exception');
        } catch (ServiceUnavailableException $e) {
            self::assertSame(1, $e->retryAfter);
        }
    }

    /**
     * @param Closure(): mixed $call
     */
    private function assertUnreadable(string $key, Closure $call): void
    {
        try {
            $call();
            self::fail("expected an exception without $key");
        } catch (TransportException $e) {
            self::assertSame('INVALID_RESPONSE', $e->errorCode);
            self::assertStringContainsString($key, $e->getMessage());
        }
    }
}
