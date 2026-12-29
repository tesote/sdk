import type {
  BatchApproveResponse,
  BatchCancelResponse,
  BatchCreateResponse,
  BatchSubmitResponse,
  BatchSummary,
} from '../models/batch.js';
import type { Beneficiary } from '../models/transaction_order.js';
import type { Transport } from '../transport.js';
import { endpointRemoved } from './removed.js';

export interface BatchOrderInput {
  destination_payment_method_id?: string | null;
  beneficiary?: Beneficiary;
  amount: string;
  currency: string;
  description: string;
  scheduled_for?: string | null;
  metadata?: Record<string, unknown>;
}

export interface BatchCreateInput {
  orders: BatchOrderInput[];
}

/** @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError. */
export class V2BatchesClient {
  // biome-ignore lint/complexity/noUselessConstructor: part of the public signature.
  constructor(_transport: Transport) {}

  async create(
    _accountId: string,
    _body: BatchCreateInput,
    _opts?: { idempotencyKey?: string },
  ): Promise<BatchCreateResponse> {
    throw endpointRemoved('batches.create');
  }

  async get(_accountId: string, _batchId: string): Promise<BatchSummary> {
    throw endpointRemoved('batches.get');
  }

  async approve(
    _accountId: string,
    _batchId: string,
    _opts?: { idempotencyKey?: string },
  ): Promise<BatchApproveResponse> {
    throw endpointRemoved('batches.approve');
  }

  async submit(
    _accountId: string,
    _batchId: string,
    _opts?: { token?: string | null; idempotencyKey?: string },
  ): Promise<BatchSubmitResponse> {
    throw endpointRemoved('batches.submit');
  }

  async cancel(
    _accountId: string,
    _batchId: string,
    _opts?: { idempotencyKey?: string },
  ): Promise<BatchCancelResponse> {
    throw endpointRemoved('batches.cancel');
  }
}
