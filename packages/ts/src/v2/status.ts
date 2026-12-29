import type { StatusResponse, WhoamiResponse } from '../models/status.js';
import { call } from '../operations.js';
import type { Transport } from '../transport.js';

export class V2StatusClient {
  constructor(private readonly transport: Transport) {}

  /** GET /v2/status — auth not required. */
  async status(): Promise<StatusResponse> {
    const res = await call<StatusResponse>(this.transport, 'GET /v2/status', { expects: 'status' });
    return res.data;
  }

  /** GET /v2/whoami — auth required. */
  async whoami(): Promise<WhoamiResponse> {
    const res = await call<WhoamiResponse>(this.transport, 'GET /v2/whoami', { expects: 'client' });
    return res.data;
  }
}
