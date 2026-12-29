<?php

declare(strict_types=1);

namespace Tesote\Sdk\Models;

/**
 * One sync of an account at the bank.
 *
 * accountsCount is only sent by get(); it is 0 in a list.
 */
final class SyncSession
{
    /**
     * @param array{type: string, message: string}|null $error
     * @param array{total_duration: ?float, complexity_score: ?float, sync_speed_score: ?float}|null $performance
     */
    public function __construct(
        public readonly string $id,
        public readonly string $status,
        public readonly string $startedAt,
        public readonly ?string $completedAt,
        public readonly int $transactionsSynced,
        public readonly int $accountsCount,
        public readonly ?array $error,
        public readonly ?array $performance,
    ) {
    }

    /**
     * @param array<string, mixed> $data
     */
    public static function fromArray(array $data): self
    {
        $error = null;
        if (is_array($data['error'] ?? null)) {
            $error = [
                'type' => (string) ($data['error']['type'] ?? ''),
                'message' => (string) ($data['error']['message'] ?? ''),
            ];
        }
        $performance = null;
        if (is_array($data['performance'] ?? null)) {
            $performance = [
                'total_duration' => self::number($data['performance']['total_duration'] ?? null),
                'complexity_score' => self::number($data['performance']['complexity_score'] ?? null),
                'sync_speed_score' => self::number($data['performance']['sync_speed_score'] ?? null),
            ];
        }

        return new self(
            id: (string) ($data['id'] ?? ''),
            status: (string) ($data['status'] ?? ''),
            startedAt: (string) ($data['started_at'] ?? ''),
            completedAt: isset($data['completed_at']) ? (string) $data['completed_at'] : null,
            transactionsSynced: (int) ($data['transactions_synced'] ?? 0),
            accountsCount: (int) ($data['accounts_count'] ?? 0),
            error: $error,
            performance: $performance,
        );
    }

    /** The API sends the scores as text. */
    private static function number(mixed $value): ?float
    {
        return is_numeric($value) ? (float) $value : null;
    }
}
