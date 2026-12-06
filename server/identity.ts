import { createHash, createPublicKey, randomBytes, timingSafeEqual, verify, X509Certificate } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmdirSync, rmSync } from 'node:fs';
import path from 'node:path';
import type { IrohEndpoint } from './iroh.ts';
import { writeStateJson } from './state-json.ts';

const secret = () => randomBytes(32).toString('base64url');
const hash = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');
const valid = (value: unknown): value is string => typeof value === 'string' && /^[A-Za-z0-9_-]{43}$/.test(value);
const matches = (value: string, digest: string) => timingSafeEqual(Buffer.from(hash(value)), Buffer.from(digest));
const isDigest = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value);
const phoneName = (value: unknown) => typeof value === 'string' && value.isWellFormed() && value.trim() &&
  [...value.trim()].length <= 64 && !/[\p{Cc}\p{Cf}]/u.test(value) ? value.trim() : undefined;

export type Channel = 'lan' | 'remote';
export type Permission = 'none' | 'read' | 'readWrite';
type Access = Readonly<{ deviceId: string; channel: Channel; permission: Permission }>;
type Connection = { channel: Channel; at: string };
type Phone = { tokenDigest: string; model?: string; name?: string; nameKind?: 'generated'; permissions: Record<Channel, Permission>; lastConnection?: Connection };
type Proof = { code?: unknown; deviceName?: unknown; pairPublicKey?: unknown; pairSignature?: unknown };
type Invitation = {
  digest: string; expires: number; unbound: Set<string>;
  used?: { deviceId: string; signature: string; token: string };
};
const isChannel = (value: unknown): value is Channel => value === 'lan' || value === 'remote';
const isPermission = (value: unknown): value is Permission => value === 'none' || value === 'read' || value === 'readWrite';

function base64url(value: unknown, limit: number): Buffer | undefined {
  if (typeof value !== 'string' || !value.length || value.length > limit || !/^[A-Za-z0-9_-]+$/.test(value)) return;
  const bytes = Buffer.from(value, 'base64url');
  return bytes.toString('base64url') === value ? bytes : undefined;
}

function signedDevice(body: Proof, fingerprint: string, code: string): string | undefined {
  const der = base64url(body.pairPublicKey, 128);
  const signature = base64url(body.pairSignature, 100);
  if (!der || !signature) return;
  try {
    const key = createPublicKey({ key: der, type: 'spki', format: 'der' });
    if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails?.namedCurve !== 'prime256v1' ||
        !key.export({ type: 'spki', format: 'der' }).equals(der)) return;
    const payload = JSON.stringify(['clovertap-pair-v2', fingerprint, code]);
    if (verify('sha256', Buffer.from(payload, 'utf8'), key, signature)) return hash(der);
  } catch { /* Invalid DER or signature. */ }
}

function openssl(): string {
  const configured = process.env.AGENT_MONITOR_OPENSSL || process.env.CLOVERTAP_OPENSSL;
  if (configured) return configured;
  if (process.platform !== 'win32') return 'openssl';
  try {
    const [git] = execFileSync('where.exe', ['git.exe'], { encoding: 'utf8' }).trim().split(/\r?\n/);
    const bundled = path.join(path.dirname(path.dirname(git)), 'mingw64', 'bin', 'openssl.exe');
    if (existsSync(bundled)) return bundled;
  } catch { /* try OpenSSL on PATH */ }
  return 'openssl.exe';
}

export class Identity {
  readonly key: string;
  readonly cert: string;
  readonly fingerprint: string;
  #authFile: string;
  #phones = new Map<string, Phone>();
  #access = new Map<string, Record<Channel, Access>>();
  #pending?: Invitation;
  // Interaction ownership follows the binding across channels and credential rotation.
  // A fresh binding after unpairing receives a new owner.
  #owners = new Map<string, object>();
  #seen = new Map<string, Connection>();

  constructor(directory: string) {
    mkdirSync(directory, { recursive: true, mode: 0o700 });
    const identity = path.join(directory, 'identity.json');
    this.#authFile = path.join(directory, 'phone.json');
    if (!existsSync(identity)) {
      const scratch = mkdtempSync(path.join(directory, 'cert-'));
      const keyFile = path.join(scratch, 'key.pem');
      const certFile = path.join(scratch, 'cert.pem');
      try {
        execFileSync(openssl(), ['req', '-new', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1',
          '-x509', '-nodes', '-sha256', '-days', '1825', '-subj', '/CN=CloverTap',
          '-keyout', keyFile, '-out', certFile,
          '-addext', 'basicConstraints=critical,CA:FALSE', '-addext', 'extendedKeyUsage=serverAuth'],
        { cwd: scratch, stdio: 'ignore', windowsHide: true, timeout: 10000 });
        writeStateJson(identity, { key: readFileSync(keyFile, 'utf8'), cert: readFileSync(certFile, 'utf8') }, true);
      } catch {
        throw new Error('无法生成 TLS 证书。请检查随包 OpenSSL，或通过 CLOVERTAP_OPENSSL 指定可执行文件。');
      } finally {
        rmSync(keyFile, { force: true });
        rmSync(certFile, { force: true });
        rmdirSync(scratch);
      }
    }
    const { key, cert } = JSON.parse(readFileSync(identity, 'utf8'));
    this.key = key;
    this.cert = cert;
    this.fingerprint = hash(new X509Certificate(cert).raw);
    if (!existsSync(this.#authFile)) return;
    const saved = JSON.parse(readFileSync(this.#authFile, 'utf8'));
    if (saved?.version !== 2 || !Array.isArray(saved.devices)) throw new Error('手机绑定记录格式无效。');
    const tokens = new Set<string>();
    for (const row of saved.devices) {
      if (!isDigest(row?.id) || !isDigest(row.tokenDigest) || tokens.has(row.tokenDigest) || this.#phones.has(row.id) ||
          !isPermission(row.permissions?.lan) || !isPermission(row.permissions?.remote)) {
        throw new Error('手机绑定记录无效。');
      }
      const lastConnection = row.lastConnection;
      if (lastConnection && (!isChannel(lastConnection.channel) || typeof lastConnection.at !== 'string' ||
          !Number.isFinite(Date.parse(lastConnection.at)))) throw new Error('手机连接时间无效。');
      this.#phones.set(row.id, { tokenDigest: row.tokenDigest, model: phoneName(row.model), name: phoneName(row.name),
        ...(row.nameKind === 'generated' ? { nameKind: 'generated' as const } : {}),
        permissions: row.permissions, lastConnection });
      tokens.add(row.tokenDigest);
      this.#syncAccess(row.id, row.permissions);
    }
  }

  get paired() { return this.#phones.size > 0; }

  invite(lanUrls: readonly string[], iroh?: IrohEndpoint): string {
    if (!lanUrls.length && !iroh) throw new Error('Pairing requires a reachable address.');
    const code = secret();
    this.#pending = { digest: hash(code), expires: Date.now() + 5 * 60_000, unbound: new Set() };
    return this.describeInvite(code, lanUrls, iroh)!;
  }

  describeInvite(code: unknown, lanUrls: readonly string[], iroh?: IrohEndpoint): string | undefined {
    const pending = this.#pending;
    if (!pending || Date.now() >= pending.expires || !valid(code) || !matches(code, pending.digest) ||
        !lanUrls.length && !iroh) return;
    return JSON.stringify({ v: 2, pin: this.fingerprint, code, lanUrls, iroh, url: lanUrls[0] });
  }

  pair(body: Proof | undefined, channel: Channel): string | undefined {
    const pending = this.#pending;
    const code = body?.code;
    if (!pending || Date.now() >= pending.expires || !body || !valid(code) || !matches(code, pending.digest)) return;
    const id = signedDevice(body, this.fingerprint, code);
    if (!id || pending.unbound.has(id)) return;
    if (pending.used) {
      const { deviceId, signature, token } = pending.used;
      if (deviceId === id && signature === body.pairSignature && this.#phones.get(id)?.tokenDigest === hash(token)) return token;
      return;
    }
    const token = secret();
    const existing = this.#phones.get(id);
    const permissions: Phone['permissions'] = existing?.permissions ?? { lan: 'readWrite', remote: 'read' };
    const lastConnection = permissions[channel] === 'none' ? existing?.lastConnection : { channel, at: new Date().toISOString() };
    const model = phoneName(body.deviceName) ?? existing?.model;
    const name = existing?.name ?? existing?.model ?? model ?? ('手机 · ' + id.slice(-4).toUpperCase());
    const nameKind = existing?.name ? existing.nameKind : !existing?.model && !model ? 'generated' : undefined;
    this.#save(new Map(this.#phones).set(id, { tokenDigest: hash(token), model, name, nameKind, permissions, lastConnection }));
    if (lastConnection) this.#seen.set(id, lastConnection);
    this.#syncAccess(id, permissions);
    pending.used = { deviceId: id, signature: body.pairSignature as string, token };
    return token;
  }

  cancelInvite(code: unknown): void {
    const pending = this.#pending;
    if (pending && valid(code) && matches(code, pending.digest)) this.#pending = undefined;
  }

  #save(phones: Map<string, Phone>) {
    writeStateJson(this.#authFile, { version: 2, devices: Array.from(phones, ([id, phone]) => ({
      id, ...phone, lastConnection: this.#latestConnection(id, phone),
    })) });
    this.#phones = phones;
  }

  #latestConnection(id: string, phone: Phone) {
    const seen = this.#seen.get(id);
    const saved = phone.lastConnection;
    return seen && (!saved || seen.at > saved.at) ? seen : saved;
  }

  #syncAccess(id: string, permissions: Phone['permissions']) {
    if (!this.#owners.has(id)) this.#owners.set(id, {});
    const old = this.#access.get(id);
    const access = (channel: Channel) => {
      const prior = old?.[channel];
      const permission = permissions[channel];
      return prior?.permission === permission ? prior : { deviceId: id, channel, permission };
    };
    this.#access.set(id, { lan: access('lan'), remote: access('remote') });
  }

  access(header: string | undefined, channel: Channel): Access | undefined {
    const token = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    if (!valid(token)) return;
    const digest = hash(token);
    for (const [id, phone] of this.#phones) {
      if (phone.tokenDigest === digest) return this.#access.get(id)?.[channel];
    }
  }

  interactionOwner(access: Access): object {
    return this.#owners.get(access.deviceId)!;
  }

  flushConnections(): void {
    if ([...this.#phones].some(([id, phone]) => this.#latestConnection(id, phone) !== phone.lastConnection)) {
      this.#save(this.#phones);
    }
  }

  current(access: Access): boolean {
    return this.#access.get(access.deviceId)?.[access.channel] === access;
  }

  connected(access: Access): void {
    if (!this.current(access) || access.permission === 'none') return;
    const id = access.deviceId;
    const phone = this.#phones.get(id)!;
    const previous = phone.lastConnection;
    const now = Date.now();
    const lastConnection = { channel: access.channel, at: new Date(now).toISOString() };
    this.#seen.set(id, lastConnection);
    if (previous?.channel === access.channel && now - Date.parse(previous.at) < 60_000) return;
    this.#save(new Map(this.#phones).set(id, { ...phone, lastConnection }));
  }

  phones() {
    return Array.from(this.#phones, ([id, phone]) => ({
      id, shortId: id.slice(-4).toUpperCase(), name: phone.name ?? phone.model ?? ('手机 · ' + id.slice(-4).toUpperCase()),
      ...(phone.nameKind === 'generated' || (!phone.name && !phone.model) ? { nameKind: 'generated' } : {}),
      model: phone.model, permissions: phone.permissions, lastConnection: this.#seen.get(id) ?? phone.lastConnection,
    }));
  }

  renamePhone(id: string, value: unknown): boolean {
    const phone = this.#phones.get(id), name = phoneName(value);
    if (!phone || !name) return false;
    this.#save(new Map(this.#phones).set(id, { ...phone, name, nameKind: undefined }));
    return true;
  }

  setPhonePermission(id: string, channel: unknown, permission: unknown): boolean {
    const phone = this.#phones.get(id);
    if (!phone || !isChannel(channel) || !isPermission(permission)) return false;
    if (phone.permissions[channel] === permission) return true;
    const permissions = { ...phone.permissions, [channel]: permission };
    this.#save(new Map(this.#phones).set(id, { ...phone, permissions }));
    this.#syncAccess(id, permissions);
    return true;
  }

  revokePhone(id: string): boolean {
    const phone = this.#phones.get(id);
    if (!phone) return false;
    const permissions = { lan: 'none', remote: 'none' } as const;
    this.#save(new Map(this.#phones).set(id, { ...phone, permissions }));
    this.#syncAccess(id, permissions);
    return true;
  }

  revokeAll(): void {
    const permissions = { lan: 'none', remote: 'none' } as const;
    this.#save(new Map(Array.from(this.#phones, ([id, phone]) => [id, { ...phone, permissions }])));
    for (const id of this.#phones.keys()) this.#syncAccess(id, permissions);
  }

  removePhone(id: string): boolean {
    if (!this.#phones.has(id)) return false;
    const remaining = new Map(this.#phones);
    remaining.delete(id);
    this.#save(remaining);
    this.#access.delete(id);
    this.#owners.delete(id);
    this.#seen.delete(id);
    this.#pending?.unbound.add(id);
    return true;
  }

  unbindAll(): void {
    this.#save(new Map());
    this.#access.clear();
    this.#owners.clear();
    this.#seen.clear();
    this.#pending = undefined;
  }
}
