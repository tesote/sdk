<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Errors\EndpointRemovedException;
use Tesote\Sdk\Models\PaymentMethod;
use Tesote\Sdk\Models\PaymentMethodList;
use Tesote\Sdk\Transport;

/**
 * The API no longer has these endpoints. Every method throws EndpointRemovedException.
 *
 * @deprecated
 */
final class PaymentMethods
{
    // @phpstan-ignore constructor.unusedParameter (the signature stays as it was)
    public function __construct(Transport $transport)
    {
    }

    /**
     * @param array{
     *     limit?: int,
     *     offset?: int,
     *     method_type?: string,
     *     currency?: string,
     *     counterparty_id?: string,
     *     verified?: 'true'|'false',
     * } $query
     */
    public function list(array $query = []): PaymentMethodList
    {
        throw new EndpointRemovedException('paymentMethods->list');
    }

    public function get(string $id): PaymentMethod
    {
        throw new EndpointRemovedException('paymentMethods->get');
    }

    /**
     * @param array{
     *     method_type: string,
     *     currency: string,
     *     label?: string|null,
     *     counterparty_id?: string|null,
     *     counterparty?: array<string, mixed>,
     *     details: array<string, mixed>,
     * } $paymentMethod
     */
    public function create(array $paymentMethod, ?string $idempotencyKey = null): PaymentMethod
    {
        throw new EndpointRemovedException('paymentMethods->create');
    }

    /**
     * @param array<string, mixed> $changes
     */
    public function update(string $id, array $changes, ?string $idempotencyKey = null): PaymentMethod
    {
        throw new EndpointRemovedException('paymentMethods->update');
    }

    public function delete(string $id, ?string $idempotencyKey = null): void
    {
        throw new EndpointRemovedException('paymentMethods->delete');
    }
}
