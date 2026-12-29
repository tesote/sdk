<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Errors\EndpointRemovedException;
use Tesote\Sdk\Models\TransactionOrder;
use Tesote\Sdk\Models\TransactionOrderList;
use Tesote\Sdk\Transport;

/**
 * The API no longer has these endpoints. Every method throws EndpointRemovedException.
 *
 * @deprecated
 */
final class TransactionOrders
{
    // @phpstan-ignore constructor.unusedParameter (the signature stays as it was)
    public function __construct(Transport $transport)
    {
    }

    /**
     * @param array{
     *     limit?: int,
     *     offset?: int,
     *     status?: string,
     *     created_after?: string,
     *     created_before?: string,
     *     batch_id?: string,
     * } $query
     */
    public function listForAccount(string $accountId, array $query = []): TransactionOrderList
    {
        throw new EndpointRemovedException('transactionOrders->listForAccount');
    }

    public function get(string $accountId, string $orderId): TransactionOrder
    {
        throw new EndpointRemovedException('transactionOrders->get');
    }

    /**
     * @param array{
     *     destination_payment_method_id?: string|null,
     *     beneficiary?: array<string, mixed>,
     *     amount: string,
     *     currency: string,
     *     description: string,
     *     scheduled_for?: string|null,
     *     idempotency_key?: string|null,
     *     metadata?: array<string, mixed>,
     * } $order
     */
    public function create(string $accountId, array $order, ?string $idempotencyKey = null): TransactionOrder
    {
        throw new EndpointRemovedException('transactionOrders->create');
    }

    public function submit(string $accountId, string $orderId, ?string $token = null, ?string $idempotencyKey = null): TransactionOrder
    {
        throw new EndpointRemovedException('transactionOrders->submit');
    }

    public function cancel(string $accountId, string $orderId, ?string $idempotencyKey = null): TransactionOrder
    {
        throw new EndpointRemovedException('transactionOrders->cancel');
    }
}
