import { localIPv4 } from '../lan.ts';
import { createHash, generateKeyPairSync, sign } from 'node:crypto';

export function phoneKey() {
  const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  const der = publicKey.export({ type: 'spki', format: 'der' });
  return {
    id: createHash('sha256').update(der).digest('hex'),
    proof({ code, pin }: { code: string; pin: string }, deviceName = '示例手机') {
      const payload = JSON.stringify(['clovertap-pair-v2', pin, code]);
      return { code, deviceName, pairPublicKey: der.toString('base64url'),
        pairSignature: sign('sha256', Buffer.from(payload), privateKey).toString('base64url') };
    },
  };
}

export function lanHost() {
  const address = localIPv4()[0]?.address;
  if (!address) throw new Error('A non-loopback IPv4 interface is required for this integration test.');
  return address;
}
