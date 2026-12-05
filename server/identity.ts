import { createHash, createHmac, randomBytes, randomInt, timingSafeEqual, X509Certificate } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmdirSync, rmSync } from 'node:fs';
import path from 'node:path';
import type { IrohEndpoint } from './iroh.ts';
import { writeStateJson } from './state-json.ts';

const secret = () => randomBytes(32).toString('base64url');
const hash = (text: string) => createHash('sha256').update(text).digest('hex');
const valid = (value: unknown): value is string => typeof value === 'string' && /^[\w-]{43}$/.test(value);
const matches = (text: string, digest: string) => timingSafeEqual(Buffer.from(hash(text)), Buffer.from(digest));
const isDigest = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value);

export type PairingPurpose = 'local' | 'remote';
export type PairingScope = 'read' | 'followup';
type PhonePermission = 'read' | 'text' | 'legacy';
type FollowupGrant = { digest: string; permission: 'text' | 'legacy' };
const phoneName = (value: unknown) => typeof value === 'string' && value.trim() &&
  [...value.trim()].length <= 64 && !/[\p{Cc}\p{Cf}]/u.test(value) ? value.trim() : undefined;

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
  #authorized = new Set<string>();
  #followup = new Set<string>();
  #remoteFollowup = new Set<string>();
  #pending = new Map<PairingPurpose, { digest: string; expires: number; scope: PairingScope }>();
  #names = new Map<string, string>();
  #grants = new Map<string, FollowupGrant>();
  #followupCode?: { digest: string; device: string; expires: number; attempts: number };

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
    this.fingerprint = createHash('sha256').update(new X509Certificate(cert).raw).digest('hex');
    if (existsSync(this.#authFile)) {
      const saved = JSON.parse(readFileSync(this.#authFile, 'utf8'));
      const digests = Array.isArray(saved?.digests) ? saved.digests : [saved?.digest];
      this.#authorized = new Set(digests.filter(isDigest));
      if (Array.isArray(saved?.followup)) {
        this.#followup = new Set(saved.followup.filter((value: unknown) => isDigest(value) && this.#authorized.has(value)));
      }
      if (Array.isArray(saved?.remoteFollowup)) {
        this.#remoteFollowup = new Set(saved.remoteFollowup.filter((value: unknown) => isDigest(value) && this.#followup.has(value)));
      }
      for (const digest of this.#authorized) {
        const name = phoneName(saved?.names?.[digest]);
        if (name) this.#names.set(digest, name);
        this.#refreshGrant(digest);
      }
    }
  }

  get paired() { return this.#authorized.size > 0; }

  invite(url: string, iroh?: IrohEndpoint, purpose: PairingPurpose = 'local', scope: PairingScope = 'read'): string {
    if (purpose === 'remote' && !iroh) throw new Error('Remote pairing requires an Iroh endpoint.');
    const code = secret();
    this.#pending.set(purpose, { digest: hash(code), expires: Date.now() + 5 * 60_000, scope });
    return JSON.stringify({ v: 1, url, pin: this.fingerprint, code, iroh, ...(purpose === 'remote' ? { pairVia: 'iroh' } : {}) });
  }

  pair(code: unknown, purpose: PairingPurpose = 'local', claimedName?: unknown): string | undefined {
    const pending = this.#pending.get(purpose);
    if (!pending || Date.now() >= pending.expires || !valid(code) || !matches(code, pending.digest)) return undefined;
    const token = secret();
    const digest = hash(token);
    const followup = pending.scope === 'followup' ? new Set([...this.#followup, digest]) : this.#followup;
    const remoteFollowup = pending.scope === 'followup' ? new Set([...this.#remoteFollowup, digest]) : this.#remoteFollowup;
    const names = new Map(this.#names);
    const name = phoneName(claimedName);
    if (name) names.set(digest, name);
    this.#saveAuthorization(new Set([...this.#authorized, digest]), followup, remoteFollowup, names);
    this.#refreshGrant(digest);
    this.#pending.delete(purpose);
    return token;
  }

  cancelInvite(code: unknown, purpose: PairingPurpose = 'remote'): void {
    const pending = this.#pending.get(purpose);
    if (pending && valid(code) && matches(code, pending.digest)) this.#pending.delete(purpose);
  }

  #authorization(header: string | undefined): string | undefined {
    const token = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
    if (!valid(token)) return undefined;
    const digest = hash(token);
    return this.#authorized.has(digest) ? digest : undefined;
  }

  #saveAuthorization(authorized: Set<string>, followup: Set<string>, remoteFollowup: Set<string>,
    names = this.#names): void {
    writeStateJson(this.#authFile, {
      digests: [...authorized],
      ...(followup.size ? { followup: [...followup] } : {}),
      ...(remoteFollowup.size ? { remoteFollowup: [...remoteFollowup] } : {}),
      ...(names.size ? { names: Object.fromEntries(names) } : {}),
    });
    this.#authorized = authorized;
    this.#followup = followup;
    this.#remoteFollowup = remoteFollowup;
    this.#names = names;
  }

  #managementId(digest: string): string {
    // Legacy records get a stable, opaque identifier without rewriting phone.json on startup.
    return createHmac('sha256', this.key).update('clovertap/phone-management/v1:').update(digest)
      .digest('hex').slice(0, 32);
  }

  #byId(id: unknown): string | undefined {
    if (typeof id !== 'string' || !/^[0-9a-f]{32}$/.test(id)) return undefined;
    return [...this.#authorized].find(digest => this.#managementId(digest) === id);
  }

  #permission(digest: string): PhonePermission {
    if (this.#remoteFollowup.has(digest)) return 'text';
    return this.#followup.has(digest) ? 'legacy' : 'read';
  }

  #refreshGrant(digest: string): void {
    const permission = this.#permission(digest);
    if (permission === 'read') this.#grants.delete(digest);
    else this.#grants.set(digest, { digest, permission });
  }

  phones() {
    return [...this.#authorized].map(digest => {
      const id = this.#managementId(digest);
      return { id, name: this.#names.get(digest) ?? ("手机 · " + id.slice(-8).toUpperCase()),
        permission: this.#permission(digest) };
    });
  }

  renamePhone(id: unknown, value: unknown): boolean {
    const digest = this.#byId(id);
    const name = phoneName(value);
    if (!digest || !name) return false;
    const names = new Map(this.#names).set(digest, name);
    this.#saveAuthorization(this.#authorized, this.#followup, this.#remoteFollowup, names);
    return true;
  }

  #setPermission(digest: string, permission: PhonePermission): void {
    const old = this.#permission(digest);
    if (old !== permission) {
      const local = new Set(this.#followup);
      const remote = new Set(this.#remoteFollowup);
      if (permission === 'read') local.delete(digest); else local.add(digest);
      if (permission === 'text') remote.add(digest); else remote.delete(digest);
      this.#saveAuthorization(this.#authorized, local, remote);
      this.#refreshGrant(digest);
    }
    if (this.#followupCode?.device === digest) this.#followupCode = undefined;
  }

  setPhonePermission(id: unknown, permission: unknown): boolean {
    const digest = this.#byId(id);
    if (!digest || (permission !== 'read' && permission !== 'text')) return false;
    this.#setPermission(digest, permission);
    return true;
  }

  accepts(header: string | undefined): boolean {
    return this.#authorization(header) !== undefined;
  }

  followupGrant(header: string | undefined, remote = false): FollowupGrant | undefined {
    const digest = this.#authorization(header);
    const grant = digest ? this.#grants.get(digest) : undefined;
    return remote && grant?.permission !== 'text' ? undefined : grant;
  }

  followupDevice(header: string | undefined, remote = false): string | undefined {
    return this.followupGrant(header, remote)?.digest;
  }

  inviteFollowup(id: unknown): { code: string; expiresAt: string } | undefined {
    const device = this.#byId(id);
    if (!device) return undefined;
    let code: string;
    do { code = String(randomInt(1_000_000)).padStart(6, '0'); }
    while (this.#followupCode && matches(code, this.#followupCode.digest));
    const expires = Date.now() + 5 * 60_000;
    this.#followupCode = { digest: hash(code), device, expires, attempts: 5 };
    return { code, expiresAt: new Date(expires).toISOString() };
  }

  authorizeFollowup(header: string | undefined, code: unknown): boolean {
    const device = this.#authorization(header);
    const pending = this.#followupCode;
    if (!device || pending?.device !== device || Date.now() >= pending.expires ||
        typeof code !== 'string' || !/^\d{6}$/.test(code)) return false;
    if (!matches(code, pending.digest)) {
      if (--pending.attempts === 0) this.#followupCode = undefined;
      return false;
    }
    this.#setPermission(device, 'legacy');
    return true;
  }

  #removePhone(digest: string): boolean {
    const remaining = new Set(this.#authorized);
    remaining.delete(digest);
    const followup = new Set(this.#followup);
    followup.delete(digest);
    const remoteFollowup = new Set(this.#remoteFollowup);
    remoteFollowup.delete(digest);
    const names = new Map(this.#names);
    names.delete(digest);
    this.#saveAuthorization(remaining, followup, remoteFollowup, names);
    this.#grants.delete(digest);
    if (this.#followupCode?.device === digest) this.#followupCode = undefined;
    return true;
  }

  unbind(header: string | undefined): boolean {
    const digest = this.#authorization(header);
    return !!digest && this.#removePhone(digest);
  }

  removePhone(id: unknown): boolean {
    const digest = this.#byId(id);
    return !!digest && this.#removePhone(digest);
  }

  revoke(): void {
    this.#saveAuthorization(new Set(), new Set(), new Set(), new Map());
    this.#grants.clear();
    this.#pending.clear();
    this.#followupCode = undefined;
  }
}
