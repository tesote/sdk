<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Errors\EndpointRemovedException;
use Tesote\Sdk\Models\BatchActionResult;
use Tesote\Sdk\Models\BatchCreated;
use Tesote\Sdk\Models\BatchSummary;
use Tesote\Sdk\Transport;

/**
 * The API no longer has these endpoints. Every method throws EndpointRemovedException.
 *
 * @deprecated
 */
final class Batches
{
    // @phpstan-ignore constructor.unusedParameter (the signature stays as it was)
    public function __construct(Transport $transport)
    {
    }

    /**
     * @param list<array<string, mixed>> $orders
     */
    public function create(string $accountId, array $orders, ?string $idempotencyKey = null): BatchCreated
    {
        throw new EndpointRemovedException('batches->create');
    }

    public function get(string $accountId, string $batchId): BatchSummary
    {
        throw new EndpointRemovedException('batches->get');
    }

    public function approve(string $accountId, string $batchId, ?string $idempotencyKey = null): BatchActionResult
    {
        throw new EndpointRemovedException('batches->approve');
    }

    public function submit(string $accountId, string $batchId, ?string $token = null, ?string $idempotencyKey = null): BatchActionResult
    {
        throw new EndpointRemovedException('batches->submit');
    }

    public function cancel(string $accountId, string $batchId, ?string $idempotencyKey = null): BatchActionResult
    {
        throw new EndpointRemovedException('batches->cancel');
    }
}
