import type {
  PaymentMethod,
  PaymentMethodDetails,
  PaymentMethodListResponse,
  PaymentMethodType,
} from '../models/payment_method.js';
import type { Transport } from '../transport.js';
import { endpointRemoved } from './removed.js';

export interface PaymentMethodListParams {
  limit?: number;
  offset?: number;
  method_type?: PaymentMethodType;
  currency?: string;
  counterparty_id?: string;
  /** Stringified boolean — the API takes "true" / "false" strings. */
  verified?: boolean;
}

export interface PaymentMethodCreateInput {
  method_type: PaymentMethodType;
  currency: string;
  label?: string | null;
  counterparty_id?: string | null;
  counterparty?: { name: string };
  details: PaymentMethodDetails;
}

export interface PaymentMethodUpdateInput {
  method_type?: PaymentMethodType;
  currency?: string;
  label?: string | null;
  counterparty_id?: string | null;
  counterparty?: { name: string };
  details?: Partial<PaymentMethodDetails>;
}

/** @deprecated The API no longer has these endpoints: every method raises EndpointRemovedError. */
export class V2PaymentMethodsClient {
  // biome-ignore lint/complexity/noUselessConstructor: part of the public signature.
  constructor(_transport: Transport) {}

  async list(_params?: PaymentMethodListParams): Promise<PaymentMethodListResponse> {
    throw endpointRemoved('paymentMethods.list');
  }

  // biome-ignore lint/correctness/useYield: it raises on the first step, as the call for a page does.
  async *listAll(_params?: PaymentMethodListParams): AsyncGenerator<PaymentMethod, void, void> {
    throw endpointRemoved('paymentMethods.listAll');
  }

  async get(_id: string): Promise<PaymentMethod> {
    throw endpointRemoved('paymentMethods.get');
  }

  async create(
    _body: PaymentMethodCreateInput,
    _opts?: { idempotencyKey?: string },
  ): Promise<PaymentMethod> {
    throw endpointRemoved('paymentMethods.create');
  }

  async update(
    _id: string,
    _body: PaymentMethodUpdateInput,
    _opts?: { idempotencyKey?: string },
  ): Promise<PaymentMethod> {
    throw endpointRemoved('paymentMethods.update');
  }

  async delete(_id: string, _opts?: { idempotencyKey?: string }): Promise<void> {
    throw endpointRemoved('paymentMethods.delete');
  }
}
