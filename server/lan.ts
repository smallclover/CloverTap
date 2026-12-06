import { execFile } from 'node:child_process';
import type { Server } from 'node:https';
import { BlockList, isIPv4 } from 'node:net';
import { networkInterfaces } from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';

export const maxLanAddresses = 4;

type LocalAddress = { address: string; cidr: string; interfaceName?: string };
type Candidate = LocalAddress & { gateway: boolean; wired: boolean };
type Snapshot = () => LocalAddress[];
type Discover = (current: LocalAddress[]) => Promise<Candidate[]>;
type Listen = (address: string, allowed: (peer: string | undefined) => boolean) => Promise<Server>;

export function localIPv4(): LocalAddress[] {
  return Object.entries(networkInterfaces()).flatMap(([name, rows]) => {
    if (process.platform !== 'win32' && /^(?:docker|veth|virbr|br-|tun|tap|tailscale|utun|vmnet|wg|zerotier)/i.test(name)) return [];
    return (rows ?? []).flatMap(row => {
      if (row.family !== 'IPv4' || row.internal || !row.cidr || !usableAddress(row.address)) return [];
      const prefix = Number(row.cidr.split('/')[1]);
      return Number.isInteger(prefix) && prefix > 0 && prefix < 32 ? [{ address: row.address, cidr: row.cidr, interfaceName: name }] : [];
    });
  });
}

function usableAddress(address: string) {
  if (!isIPv4(address)) return false;
  const [first, second] = address.split('.').map(Number);
  return first > 0 && first < 224 && first !== 127 && (first !== 169 || second !== 254);
}

const queryWindows = promisify(execFile);
const physicalAddresses = "$ErrorActionPreference='Stop'; @(" +
  "Get-NetIPConfiguration -All | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.NetAdapter.HardwareInterface } | " +
  "ForEach-Object { $adapter=$_; $wired=$adapter.NetAdapter.MediaType -notmatch '802\\.11|Wireless|Native'; " +
  "$gateway=@($adapter.IPv4DefaultGateway | Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' }).Count -gt 0; " +
  "$adapter.IPv4Address | Where-Object { $_.AddressState -eq 'Preferred' -and !$_.SkipAsSource } | " +
  "ForEach-Object { [pscustomobject]@{address=$_.IPAddress; gateway=$gateway; wired=$wired} } }) | ConvertTo-Json -Compress";

async function discoverPhysical(current: LocalAddress[]): Promise<Candidate[]> {
  if (!current.length) return [];
  if (process.platform !== 'win32') return current.map(row => ({ ...row, gateway: false, wired: false }));
  const ps = path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const { stdout } = await queryWindows(ps, ['-NoProfile', '-NonInteractive', '-Command', physicalAddresses],
    { windowsHide: true, timeout: 7000, maxBuffer: 128 * 1024, encoding: 'utf8' });
  if (!stdout.trim()) return [];
  const result: unknown = JSON.parse(stdout);
  const rows = (Array.isArray(result) ? result : [result]) as { address?: unknown; gateway?: unknown; wired?: unknown }[];
  return current.flatMap(row => {
    const network = rows.find(data => data?.address === row.address);
    return network ? [{ ...row, gateway: network.gateway === true, wired: network.wired === true }] : [];
  });
}

function addressKey(row: LocalAddress) {
  return JSON.stringify([row.interfaceName, row.cidr]);
}
function signature(rows: LocalAddress[]) {
  return rows.map(addressKey).sort().join(',');
}

export class LanListeners {
  readonly #port: number;
  readonly #listen: Listen;
  readonly #snapshot: Snapshot;
  readonly #discover: Discover;
  #active = new Map<string, { row: LocalAddress; server: Server }>();
  #inventory?: { signature: string; until: number; rows: Candidate[] };
  #checking?: Promise<void>;
  #stopped = false;

  constructor(port: number, listen: Listen, options: { address?: string; snapshot?: Snapshot; discover?: Discover } = {}) {
    this.#port = port;
    this.#listen = listen;
    this.#snapshot = options.snapshot ?? localIPv4;
    this.#discover = options.discover ?? (options.address
      ? async rows => rows.filter(row => row.address === options.address).map(row => ({ ...row, gateway: false, wired: false }))
      : discoverPhysical);
  }

  get urls(): string[] {
    return [...this.#active.keys()].map(address => 'https://' + address + ':' + this.#port);
  }

  #remove(address: string) {
    const entry = this.#active.get(address);
    if (!entry) return;
    this.#active.delete(address);
    entry.server.close();
    entry.server.closeAllConnections();
  }

  refresh(): Promise<void> {
    if (this.#stopped) return Promise.resolve();
    const current = this.#snapshot();
    for (const [address, entry] of this.#active) {
      if (!current.some(row => addressKey(row) === addressKey(entry.row))) this.#remove(address);
    }
    return this.#checking ??= this.#update(current).finally(() => { this.#checking = undefined; });
  }

  async #update(current: LocalAddress[]) {
    const liveSignature = signature(current);
    let inventory = this.#inventory;
    if (!inventory || inventory.signature !== liveSignature || inventory.until <= Date.now()) {
      try {
        inventory = { signature: liveSignature, until: Date.now() + 15_000, rows: await this.#discover(current) };
        this.#inventory = inventory;
      } catch {
        // Keep confirmed live interfaces through a transient Windows inventory failure.
        return;
      }
    }
    if (this.#stopped || signature(this.#snapshot()) !== liveSignature) return;

    const ordered = inventory.rows.toSorted((a, b) => Number(b.gateway) - Number(a.gateway) ||
      Number(b.wired) - Number(a.wired) || a.address.localeCompare(b.address, 'en', { numeric: true }));
    const preferred = ordered.filter((row, index) => ordered.findIndex(other => other.address === row.address) === index)
      .slice(0, maxLanAddresses);
    for (const address of this.#active.keys()) {
      if (!preferred.some(row => row.address === address)) this.#remove(address);
    }
    const selected = new Map<string, { row: LocalAddress; server: Server }>();
    for (const row of preferred) {
      if (selected.size === maxLanAddresses || this.#stopped) break;
      if (selected.has(row.address)) continue;
      const existing = this.#active.get(row.address);
      if (existing) { selected.set(row.address, existing); continue; }
      const [ip, prefix] = row.cidr.split('/');
      const subnet = new BlockList();
      subnet.addSubnet(ip, Number(prefix), 'ipv4');
      try {
        let server: Server | undefined;
        const allowed = (peer: string | undefined) => !this.#stopped && !!peer && isIPv4(peer) &&
          subnet.check(peer, 'ipv4') && server?.listening === true && this.#active.get(row.address)?.server === server &&
          this.#snapshot().some(candidate => addressKey(candidate) === addressKey(row));
        server = await this.#listen(row.address, allowed);
        if (this.#stopped || !this.#snapshot().some(candidate => addressKey(candidate) === addressKey(row))) {
          server.close();
          server.closeAllConnections();
          continue;
        }
        const entry = { row, server };
        this.#active.set(row.address, entry);
        selected.set(row.address, entry);
      } catch {
        // Another process may own one address. The other addresses keep working.
      }
    }
    if (this.#stopped) return;
    for (const address of this.#active.keys()) if (!selected.has(address)) this.#remove(address);
    this.#active = selected;
  }

  stop() {
    this.#stopped = true;
    for (const address of this.#active.keys()) this.#remove(address);
  }
}
