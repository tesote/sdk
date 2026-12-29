import type {
  Beneficiary,
  TransactionOrder,
  TransactionOrderListResponse,
  TransactionOrderStatus,
} from '../models/transaction_order.js';
import type { Transport } from '../transport.js';
import { endpointRemoved } from './removed.js';

export interface TransactionOrderListParams {
  limit?: number;
  offset?: number;
  status?: TransactionOrderStatus;
  created_after?: string;
  created_before?: string;
  batch_id?: string;
}

export interface TransactionOrderCreateInput {
  destination_payment_method_id?: string | null;
  beneficiary?: Beneficiary;
  amount: string;
  currency: string;
  description: string;
  scheduled_for?: string | null;
  idempotency_key?: string | null;
  metadata?: Record<string, unknown>;
}

export interface TransactionOrderSubmitOptions {
  /** Token (e.g. MFA/OTP) some banks require. */
  token?: string | null;
  /** Idempotency key for the submit request itself. */
  idempotencyKey?: string;
}

/** @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError. */
export class V2TransactionOrdersClient {
  // biome-ignore lint/complexity/noUselessConstructor: part of the public signature.
  constructor(_transport: Transport) {}

  async list(
    _accountId: string,
    _params?: TransactionOrderListParams,
  ): Promise<TransactionOrderListResponse> {
    throw endpointRemoved('transactionOrders.list');
  }

  // biome-ignore lint/correctness/useYield: it raises on the first step, as the call for a page does.
  async *listAll(
    _accountId: string,
    _params?: TransactionOrderListParams,
  ): AsyncGenerator<TransactionOrder, void, void> {
    throw endpointRemoved('transactionOrders.listAll');
  }

  async get(_accountId: string, _orderId: string): Promise<TransactionOrder> {
    throw endpointRemoved('transactionOrders.get');
  }

  async create(
    _accountId: string,
    _body: TransactionOrderCreateInput,
    _opts?: { idempotencyKey?: string },
  ): Promise<TransactionOrder> {
    throw endpointRemoved('transactionOrders.create');
  }

  async submit(
    _accountId: string,
    _orderId: string,
    _opts?: TransactionOrderSubmitOptions,
  ): Promise<TransactionOrder> {
    throw endpointRemoved('transactionOrders.submit');
  }

  async cancel(
    _accountId: string,
    _orderId: string,
    _opts?: { idempotencyKey?: string },
  ): Promise<TransactionOrder> {
    throw endpointRemoved('transactionOrders.cancel');
  }
}
