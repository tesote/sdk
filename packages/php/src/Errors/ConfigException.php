<?php

declare(strict_types=1);

namespace Tesote\Sdk\Errors;

use RuntimeException;

/**
 * Bad SDK config or a bad argument. Raised before anything is sent.
 *
 * Intentionally not a TesoteException: it predates the request lifecycle,
 * so the request-summary / attempts fields aren't meaningful.
 */
final class ConfigException extends RuntimeException
{
}
