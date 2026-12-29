import { EndpointRemovedError } from '../errors.js';

/** The error of a method whose endpoint the API has taken away. Nothing was sent. */
export function endpointRemoved(method: string): EndpointRemovedError {
  return new EndpointRemovedError({
    errorCode: 'ENDPOINT_REMOVED',
    message: `${method}: the API no longer has this endpoint, and no other replaces it`,
  });
}
