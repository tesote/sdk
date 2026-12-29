import type { StatusResponse, WhoamiResponse } from '../models/status.js';
import { call } from '../operations.js';
import type { Transport } from '../transport.js';

export class V1StatusClient {
  constructor(private readonly transport: Transport) {}

  /** GET /status — auth not required. */
  async status(): Promise<StatusResponse> {
    const res = await call<StatusResponse>(this.transport, 'GET /status', { expects: 'status' });
    return res.data;
  }

  /** GET /whoami — auth required. */
  async whoami(): Promise<WhoamiResponse> {
    const res = await call<WhoamiResponse>(this.transport, 'GET /whoami', { expects: 'client' });
    return res.data;
  }
}
