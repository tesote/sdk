<?php

declare(strict_types=1);

namespace Tesote\Sdk\Tests;

use Closure;
use PHPUnit\Framework\Attributes\DataProvider;
use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Tests\Support\TestCaseBase;
use Tesote\Sdk\V1\Client as V1Client;
use Tesote\Sdk\V2\Client;

/** Every option of every method reaches the wire under its name, and nothing else does. */
final class OptionsTest extends TestCaseBase
{
    private const PAGE = ['total_count' => 0, 'total_pages' => 0, 'has_more' => false];
    private const ANY_ANSWER = [
        'accounts' => [], 'transactions' => [], 'sessions' => [], 'results' => [], 'pagination' => self::PAGE,
        'added' => [], 'modified' => [], 'removed' => [], 'has_more' => false, 'sync_session_id' => 's1',
    ];

    /**
     * @return array<string, Closure(V1Client, Client, array<string, int|string>): mixed>
     */
    private static function calls(): array
    {
        $account = static function (array $given): array {
            $given['account_id'] = $given['tesote_account_id'];
            unset($given['tesote_account_id']);
            return $given;
        };
        return [
            'GET /v1/accounts' => static fn (V1Client $v1, $_, array $all) => $v1->accounts->list($all),
            'GET /v1/accounts/{account_id}/transactions' =>
                static fn (V1Client $v1, $_, array $all) => $v1->accounts->listTransactions('a1', $all),
            'GET /v2/accounts' => static fn ($_, Client $v2, array $all) => $v2->accounts->list($all),
            'POST /v2/accounts/{account_id}/sync' => static fn ($_, Client $v2) => $v2->accounts->sync('a1', 'mine'),
            'GET /v2/accounts/{account_id}/transactions' =>
                static fn ($_, Client $v2, array $all) => $v2->accounts->listTransactions('a1', $all),
            'GET /v2/accounts/{account_id}/transactions/export' =>
                static fn ($_, Client $v2, array $all) => $v2->accounts->exportTransactions('a1', $all),
            'POST /v2/accounts/{account_id}/transactions/sync' =>
                static fn ($_, Client $v2, array $all) => $v2->accounts->syncTransactions('a1', $all, 'mine'),
            'GET /v2/accounts/{account_id}/sync_sessions' =>
                static fn ($_, Client $v2, array $all) => $v2->syncSessions->listForAccount('a1', $all),
            'POST /v2/transactions/sync' =>
                static fn ($_, Client $v2, array $all) => $v2->transactions->sync($account($all), 'mine'),
            'POST /v2/transactions/bulk' =>
                static fn ($_, Client $v2) => $v2->transactions->bulk([
                    'account_ids' => ['a1'], 'page' => 7, 'per_page' => 7,
                    'start_date' => 'start_date', 'end_date' => 'end_date',
                ], 'mine'),
            'GET /v2/transactions/search' =>
                static fn ($_, Client $v2, array $all) => $v2->transactions->search($account($all)),
        ];
    }

    /**
     * @return iterable<string, array{string, list<string>}>
     */
    public static function operations(): iterable
    {
        foreach (Operations::PARAMETERS as $operation => $names) {
            if ($names !== [] || isset(self::calls()[$operation])) {
                yield $operation => [$operation, $names];
            }
        }
    }

    /**
     * @param list<string> $names
     */
    #[DataProvider('operations')]
    public function testEveryOptionIsSentUnderItsName(string $operation, array $names): void
    {
        $this->enqueueOk(self::ANY_ANSWER);
        $transport = $this->makeTransport();
        $clients = [new V1Client(['transport' => $transport]), new Client(['transport' => $transport])];
        $all = [];
        foreach ($names as $name) {
            $all[$name] = in_array($name, ['page', 'per_page', 'limit', 'offset'], true) ? 7 : $name;
        }
        self::calls()[$operation](...$clients, ...[$all]);

        if (str_starts_with($operation, 'GET')) {
            parse_str((string) parse_url($this->lastUrl(), PHP_URL_QUERY), $wire);
        } else {
            $wire = (array) json_decode((string) $this->lastBody(), true);
            self::assertSame('mine', $this->lastHeaders()['Idempotency-Key']);
        }
        self::assertEqualsCanonicalizing($names, array_keys($wire));
        foreach ($wire as $name => $value) {
            self::assertContains($value, [$name, 7, '7', ['a1']]);
        }
    }
}
