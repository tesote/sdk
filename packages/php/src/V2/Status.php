<?php

declare(strict_types=1);

namespace Tesote\Sdk\V2;

use Tesote\Sdk\Internal\Operations;
use Tesote\Sdk\Models\StatusInfo;
use Tesote\Sdk\Models\WhoAmI;
use Tesote\Sdk\Transport;

/** GET /v2/status (no auth) and GET /v2/whoami. */
final class Status
{
    public function __construct(private readonly Transport $transport)
    {
    }

    public function check(): StatusInfo
    {
        return StatusInfo::fromArray(Operations::call($this->transport, 'GET /v2/status', expects: 'status'));
    }

    public function whoami(): WhoAmI
    {
        return WhoAmI::fromArray(Operations::call($this->transport, 'GET /v2/whoami', expects: 'client'));
    }
}
