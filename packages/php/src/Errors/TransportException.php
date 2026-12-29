<?php

declare(strict_types=1);

namespace Tesote\Sdk\Errors;

/**
 * Anything that prevented us from getting a usable HTTP response.
 *
 * Subclasses split DNS/connection (NetworkException), timeouts
 * (TimeoutException) and TLS handshake failures (TlsException). Thrown itself,
 * with INVALID_RESPONSE, when a success answer cannot be read.
 */
class TransportException extends TesoteException
{
    /** errorCode of a 2xx answer that is not what the operation returns. */
    public const INVALID_RESPONSE = 'INVALID_RESPONSE';
}
