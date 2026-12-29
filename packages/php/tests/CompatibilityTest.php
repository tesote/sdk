<?php

declare(strict_types=1);

namespace Tesote\Sdk\Tests;

use PHPUnit\Framework\Attributes\DataProvider;
use Tesote\Sdk\Errors\ApiException;
use Tesote\Sdk\Models\BulkAccountResult;
use Tesote\Sdk\Models\BulkResult;
use Tesote\Sdk\Models\SyncSessionList;
use Tesote\Sdk\Models\TransactionSearchResult;
use Tesote\Sdk\Tests\Support\TestCaseBase;
use Tesote\Sdk\V2\Client;

/** What version 0.2.0 took, the SDK still takes. */
final class CompatibilityTest extends TestCaseBase
{
    public function testASearchResultTakesATotalWithoutPagination(): void
    {
        $result = TransactionSearchResult::fromArray(['transactions' => [['id' => 't1']], 'total' => 4]);
        self::assertCount(1, $result->transactions);
        self::assertSame(4, $result->total);
        self::assertNull($result->pagination);
    }

    public function testABulkResultTakesBulkResults(): void
    {
        $given = ['account_id' => 'a1', 'pagination' => ['has_more' => true, 'per_page' => 5]];
        $rows = BulkResult::fromArray(['bulk_results' => [$given]])->bulkResults;
        self::assertCount(1, $rows);
        self::assertSame('a1', $rows[0]->accountId);
        self::assertTrue($rows[0]->pagination->hasMore);
    }

    public function testAnAccountOfABulkResultWithoutAPageSizeHasNoMore(): void
    {
        self::assertFalse(BulkAccountResult::fromArray(['account_id' => 'a1'])->pagination->hasMore);
    }

    public function testAListOfSessionsTakesItsPageFromTheData(): void
    {
        $page = SyncSessionList::fromArray(
            ['sync_sessions' => [['id' => 's1']], 'limit' => 1, 'offset' => 3, 'has_more' => false],
        );
        self::assertCount(1, $page->syncSessions);
        self::assertSame([1, 3, false], [$page->limit, $page->offset, $page->hasMore]);
        $empty = SyncSessionList::fromArray([]);
        self::assertSame([0, 0, false], [$empty->limit, $empty->offset, $empty->hasMore]);
    }

    /**
     * @return iterable<string, array{string}>
     */
    public static function refusedScopes(): iterable
    {
        yield 'account' => ['FORBIDDEN_ACCOUNT_SCOPE'];
        yield 'action' => ['FORBIDDEN_ACTION_SCOPE'];
    }

    #[DataProvider('refusedScopes')]
    public function testARefusedScopeIsStillAnApiException(string $code): void
    {
        $this->enqueueError(403, ['error_code' => $code]);
        $this->expectException(ApiException::class);
        (new Client(['transport' => $this->makeTransport()]))->accounts->list();
    }
}
