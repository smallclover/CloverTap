import assert from 'node:assert/strict';
import type { Server } from 'node:https';
import test from 'node:test';
import { LanListeners } from '../lan.ts';

function interfaceRow(interfaceName: string, address: string, gateway: boolean, wired: boolean, prefix = 24) {
  return { interfaceName, address, cidr: address + '/' + prefix, gateway, wired };
}

test('prioritizes routed physical links, bounds listeners, and withdraws an old subnet immediately', async () => {
  const wired = interfaceRow('Ethernet', '192.168.2.10', true, true);
  const wifi = interfaceRow('Wi-Fi', '192.168.3.10', true, false);
  const old = interfaceRow('vEthernet (Default Switch)', '172.25.1.10', false, true);
  const extra = [2, 3, 4, 5].map(last => interfaceRow('Spare ' + last, '10.0.0.' + last, false, true));
  let addresses = [old, ...extra, wifi, wired];
  let peak = 0;
  const active = new Map<string, (peer: string | undefined) => boolean>();
  const seen: Array<(peer: string | undefined) => boolean> = [];
  const listener = new LanListeners(47831, async (address, allowed) => {
    active.set(address, allowed);
    seen.push(allowed);
    peak = Math.max(peak, active.size);
    return {
      listening: true,
      close() { active.delete(address); this.listening = false; },
      closeAllConnections() {},
    } as unknown as Server;
  }, {
    snapshot: () => addresses,
    discover: async () => addresses.filter(row => !row.interfaceName.startsWith('vEthernet')),
  });
  await listener.refresh();
  assert.deepEqual(listener.urls, ['https://192.168.2.10:47831', 'https://192.168.3.10:47831',
    'https://10.0.0.2:47831', 'https://10.0.0.3:47831']);
  const acceptsOriginal = active.get(wired.address)!;
  assert.equal(acceptsOriginal('192.168.2.99'), true);
  assert.equal(acceptsOriginal('192.168.3.99'), false);
  assert.equal(acceptsOriginal('127.0.0.1'), false);
  addresses = [old, wifi, interfaceRow('Ethernet', '192.168.8.12', true, true)];
  assert.equal(acceptsOriginal('192.168.2.99'), false);
  await listener.refresh();
  assert.deepEqual(listener.urls, ['https://192.168.8.12:47831', 'https://192.168.3.10:47831']);
  assert.equal(active.has(wired.address), false);
  addresses = [];
  await listener.refresh();
  assert.deepEqual(listener.urls, []);
  assert.ok(seen.every(accepts => !accepts('192.168.8.99')));
  assert.ok(peak <= 4);
  listener.stop();
});
