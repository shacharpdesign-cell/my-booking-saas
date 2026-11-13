import { isIP } from 'node:net';

export function getTrustedClientIp(headers, isVercelRuntime) {
  if (isVercelRuntime !== true) return null;

  const address = headers.get('x-forwarded-for');
  if (typeof address !== 'string' || isIP(address) === 0) return null;
  return address;
}
