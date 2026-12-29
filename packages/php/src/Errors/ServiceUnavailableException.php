<?php

declare(strict_types=1);

namespace Tesote\Sdk\Errors;

/** 503 without a code of its own — service unavailable (pause mode, planned downtime). Backoff and retry. */
class ServiceUnavailableException extends ApiException
{
}
