<?php

declare(strict_types=1);

namespace Tesote\Sdk\Errors;

/** 422 ACCOUNT_NOT_SYNCABLE — no bank connection of the account can be synced. */
final class AccountNotSyncableException extends UnprocessableContentException
{
}
