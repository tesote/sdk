<?php

declare(strict_types=1);

namespace Tesote\Sdk\Tests;

use PHPUnit\Framework\Attributes\DataProvider;
use Tesote\Sdk\Cache\CacheBackend;
use Tesote\Sdk\Cache\InMemoryCache;
use Tesote\Sdk\Errors\ApiException;
use Tesote\Sdk\Errors\ConfigException;
use Tesote\Sdk\Errors\ServiceUnavailableException;
use Tesote\Sdk\Errors\TransportException;
use Tesote\Sdk\Http\CurlResult;
use Tesote\Sdk\Tests\Support\TestCaseBase;
use Tesote\Sdk\V1\Client as V1Client;
use Tesote\Sdk\V2\Client;

/** What the transport sends again, what it caches, and which answers it refuses. */
final class TransportSafetyTest extends TestCaseBase
{
    /**
     * @return iterable<string, array{CurlResult}>
     */
    public static function failuresAfterWhichTheApiMayHaveActed(): iterable
    {
        foreach ([502, 503, 504] as $status) {
            yield (string) $status => [new CurlResult($status, '{}', [], 0, '')];
        }
        yield 'timeout' => [new CurlResult(0, '', [], CURLE_OPERATION_TIMEOUTED, 'timed out')];
        yield 'reset' => [new CurlResult(0, '', [], CURLE_RECV_ERROR, 'reset')];
    }

    #[DataProvider('failuresAfterWhichTheApiMayHaveActed')]
    public function testPostIsSentOnce(CurlResult $failure): void
    {
        $this->curl->enqueue($failure);
        $this->enqueueOk([]);
        try {
            $this->makeTransport()->request('POST', '/v2/accounts/a1/sync', null, [], ['idempotencyKey' => 'mine']);
            self::fail('expected an exception');
        } catch (ApiException | TransportException) {
            self::assertCount(1, $this->curl->calls);
        }
    }

    #[DataProvider('failuresAfterWhichTheApiMayHaveActed')]
    public function testPostMarkedRetrySafeIsSentAgain(CurlResult $failure): void
    {
        $this->curl->enqueue($failure);
        $this->enqueueOk([]);
        $this->makeTransport()->request('POST', '/v2/transactions/bulk', null, [], ['retrySafe' => true]);
        self::assertCount(2, $this->curl->calls);
    }

    /**
     * @return iterable<string, array{string, int}>
     */
    public static function methods(): iterable
    {
        yield 'HEAD' => ['HEAD', 2];
        yield 'PROPPATCH' => ['PROPPATCH', 1];
        yield 'OPTIONS' => ['OPTIONS', 1];
    }

    #[DataProvider('methods')]
    public function testOnlyAReadIsSentAgainUnasked(string $method, int $times): void
    {
        $this->enqueueError(503, []);
        $this->enqueueRaw('');
        try {
            $this->makeTransport()->request($method, '/v2/accounts');
        } catch (ServiceUnavailableException) {
            self::assertSame(1, $times);
        }
        self::assertCount($times, $this->curl->calls);
    }

    public function testAnythingButAReadIsNotCached(): void
    {
        $transport = $this->makeTransport(['cache' => new InMemoryCache()]);
        foreach ([1, 2] as $n) {
            $this->enqueueOk(['n' => $n]);
            $answer = $transport->request('PROPPATCH', '/v2/accounts', null, ['n' => $n], ['cacheTtl' => 60]);
            self::assertSame(['n' => $n], $answer);
        }
    }

    public function testNoAttemptAtAllIsRefused(): void
    {
        foreach ([0, -1] as $attempts) {
            try {
                $this->makeTransport(['maxAttempts' => $attempts]);
                self::fail("expected an exception for $attempts");
            } catch (ConfigException $e) {
                self::assertStringContainsString('maxAttempts', $e->getMessage());
            }
        }
    }

    public function testAPageSizeBelowOneIsRefusedBeforeAnythingIsSent(): void
    {
        $transport = $this->makeTransport();
        $client = new Client(['transport' => $transport]);
        foreach ([0, -1] as $size) {
            foreach (
                [
                    static fn (): mixed => $client->syncSessions->listForAccount('a1', ['limit' => $size]),
                    static fn (): mixed => $client->accounts->listTransactions('a1', ['per_page' => $size]),
                    static fn (): mixed => $client->transactions->search(['q' => 'x', 'per_page' => $size]),
                    static fn (): mixed => $client->transactions->bulk(['account_ids' => ['a1'], 'limit' => $size]),
                    static fn (): mixed => (new V1Client(['transport' => $transport]))->accounts->list(
                        ['per_page' => $size],
                    ),
                ] as $call
            ) {
                try {
                    $call();
                    self::fail("expected an exception for $size");
                } catch (ConfigException $e) {
                    self::assertStringContainsString('1', $e->getMessage());
                }
            }
        }
        self::assertSame([], $this->curl->calls);
    }

    public function testASyncTakesNothingInOptions(): void
    {
        $client = new Client(['transport' => $this->makeTransport()]);
        foreach ([['cursor' => 'now'], ['include_running_balance' => true]] as $options) {
            foreach (
                [
                    static fn (): mixed => $client->accounts->syncTransactions(
                        'a1',
                        ['cursor' => 'c0', 'options' => $options],
                    ),
                    static fn (): mixed => $client->transactions->sync(['account_id' => 'a1', 'options' => $options]),
                ] as $call
            ) {
                try {
                    $call();
                    self::fail('expected an exception');
                } catch (ConfigException $e) {
                    self::assertStringContainsString((string) array_key_first($options), $e->getMessage());
                }
            }
        }
    }

    public function testPostIsSentAgainAfter429(): void
    {
        $this->enqueueError(429, ['error_code' => 'RATE_LIMIT_EXCEEDED'], ['retry-after' => '0']);
        $this->enqueueOk([]);
        $this->makeTransport()->request('POST', '/v2/accounts/a1/sync', null, []);
        self::assertCount(2, $this->curl->calls);
    }

    public function testTheseCodesAreNeverRepeated(): void
    {
        foreach (['QUERY_TIMEOUT' => 503, 'SYNC_RATE_LIMIT_EXCEEDED' => 429] as $code => $status) {
            $this->setUp();
            $this->enqueueError($status, ['error_code' => $code, 'retry_after' => 3600]);
            $this->enqueueOk([]);
            try {
                $this->makeTransport()->request('GET', '/v2/transactions/search');
                self::fail("expected an exception for $code");
            } catch (ApiException $e) {
                self::assertSame($code, $e->errorCode);
                self::assertSame(3600, $e->retryAfter);
                self::assertCount(1, $this->curl->calls);
                self::assertSame($status === 503, $e instanceof ServiceUnavailableException);
            }
        }
    }

    public function testA503WithoutACodeIsServiceUnavailable(): void
    {
        $this->enqueueError(503, ['error' => 'paused', 'retry_after' => 60]);
        $this->expectException(ServiceUnavailableException::class);
        $this->makeTransport(['maxAttempts' => 1])->request('GET', '/v2/accounts');
    }

    public function testASuccessBodyThatIsNotJsonRaisesAndIsNotCached(): void
    {
        $this->enqueueRaw('{"accounts":[');
        $this->enqueueOk(['accounts' => []]);
        $transport = $this->makeTransport(['cache' => new InMemoryCache()]);
        try {
            $transport->request('GET', '/v2/accounts', null, null, ['cacheTtl' => 60]);
            self::fail('expected an exception');
        } catch (TransportException $e) {
            self::assertSame('INVALID_RESPONSE', $e->errorCode);
            self::assertSame(200, $e->httpStatus);
        }
        $body = $transport->request('GET', '/v2/accounts', null, null, ['cacheTtl' => 60]);
        self::assertSame(['accounts' => []], $body);
    }

    public function testCacheIsSeparatePerApiKeyAndBaseUrl(): void
    {
        $shared = new class () implements CacheBackend {
            /** @var array<string, array{body: mixed, headers: array<string, string>, status: int}> */
            public array $entries = [];

            public function get(string $key): ?array
            {
                return $this->entries[$key] ?? null;
            }

            public function set(string $key, array $value, int $ttlSeconds): void
            {
                $this->entries[$key] = $value;
            }

            public function delete(string $key): void
            {
                unset($this->entries[$key]);
            }
        };
        foreach (['first', 'second', 'third'] as $owner) {
            $this->enqueueOk(['owner' => $owner]);
        }
        $read = fn (string $key, string $base = 'https://api.example.test'): mixed => $this
            ->makeTransport(['apiKey' => $key, 'baseUrl' => $base, 'cache' => $shared])
            ->request('GET', '/v2/accounts', null, null, ['cacheTtl' => 60])['owner'] ?? null;

        self::assertSame('first', $read('sk_first_tail'));
        self::assertSame('second', $read('sk_second_tail'));
        self::assertSame('third', $read('sk_first_tail', 'https://other.example.test'));
        self::assertSame('first', $read('sk_first_tail'));
        self::assertStringNotContainsString('tail', implode(' ', array_keys($shared->entries)));
    }

    public function testAnEmptyBodyIsAnObject(): void
    {
        $this->enqueueOk([]);
        $this->makeTransport()->request('POST', '/v2/accounts/a1/sync', null, []);
        self::assertSame('{}', $this->lastBody());
    }
}
