import { spawn } from 'node:child_process';
import type { ChildProcessWithoutNullStreams } from 'node:child_process';
import { closeSync, mkdirSync, openSync, readSync } from 'node:fs';
import { isIP } from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export type IrohEndpoint = { endpointId: string; relayUrl?: string; customRelay?: true };
export type LaunchIroh = (state: string, port: number, relay?: string) => ChildProcessWithoutNullStreams;

const executable = fileURLToPath(new URL('../dist/clover-iroh.exe', import.meta.url));
const supervisor = fileURLToPath(import.meta.url);
const localAccess = '已配置的局域网入口仍可使用。';

export const launchIroh: LaunchIroh = (state, port, relay) => spawn(process.execPath,
  [supervisor, state, String(port), ...(relay ? [relay] : [])], { windowsHide: true, stdio: 'pipe' });

export function configuredRelay(state: string): string | undefined {
  let fd: number;
  try { fd = openSync(path.join(path.dirname(state), 'desktop-relay.txt'), 'r'); }
  catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT') return undefined;
    throw error;
  }
  const bytes = Buffer.alloc(1024);
  let size: number;
  try { size = readSync(fd, bytes); }
  finally { closeSync(fd); }
  if (size === bytes.length) throw new Error('Invalid relay configuration');
  const relay = new TextDecoder('utf-8', { fatal: true }).decode(bytes.subarray(0, size)).trim();
  if (!relay) return undefined;
  const label = '[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?';
  if (relay.length > 240 || !new RegExp(`^https://${label}(?:\\.${label})*\\.?(?::[1-9][0-9]{0,4})?/?$`, 'i').test(relay)) {
    throw new Error('Invalid relay origin');
  }
  const url = new URL(relay);
  if (isIP(url.hostname) || url.href.length > 240) throw new Error('Invalid relay origin');
  return url.href;
}

export function superviseIroh(start: () => ChildProcessWithoutNullStreams) {
  // If the service is forcibly terminated, EOF stops the bridge before the old
  // ephemeral port can be used as a target by an orphaned process.
  const native = start();
  const stop = () => { native.kill(); };
  process.stdin.once('end', stop).once('error', stop).resume();
  process.stdout.once('error', stop);
  process.stderr.once('error', stop);
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  native.stdout.pipe(process.stdout, { end: false });
  native.stderr.pipe(process.stderr, { end: false });
  native.once('error', (error: NodeJS.ErrnoException) => {
    console.log(JSON.stringify({ type: 'launchError', code: error.code }));
  });
  native.once('close', (code) => {
    process.exitCode = code ?? 1;
    process.stdin.destroy();
  });
}

// The official relay map bundled with the Iroh 1.6 transport.
const officialRelays = ['aps1-1', 'euc1-1', 'use1-1', 'usw1-1']
  .map(region => 'https://' + region + '.relay.n0.iroh.link/');

export async function probeRelay(origins: string[]) {
  const abort = new AbortController();
  const check = (origin: string) => new Promise<string>((resolve, reject) => {
    const https = new URL(origin);
    if (https.protocol !== 'https:' || https.username || https.password || https.pathname !== '/' || https.search || https.hash) {
      return reject(new Error('Invalid HTTPS relay origin'));
    }
    const url = new URL('/relay', https);
    url.protocol = 'wss:';
    const socket = new WebSocket(url, ['iroh-relay-v3', 'iroh-relay-v2']);
    let settled = false;
    const timer = setTimeout(() => finish(false), 5000);
    const cancel = () => finish(false);
    function finish(ok: boolean) {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      abort.signal.removeEventListener('abort', cancel);
      socket.close();
      if (ok) resolve(https.hostname);
      else reject(new Error('Iroh relay handshake failed'));
    }
    abort.signal.addEventListener('abort', cancel, { once: true });
    socket.addEventListener('error', () => finish(false), { once: true });
    socket.addEventListener('close', () => finish(false), { once: true });
    socket.addEventListener('message', event => finish(
      typeof event.data !== 'string' && /^iroh-relay-v[23]$/.test(socket.protocol)), { once: true });
  });
  try { return await Promise.any(origins.map(check)); }
  finally { abort.abort(); }
}

if (import.meta.main ?? (process.argv[1] && path.resolve(process.argv[1]) === supervisor)) {
  const [, , state, port, relay] = process.argv;
  if (state === '--probe-relay') {
    probeRelay(port ? [port] : officialRelays).then(
      host => console.log(JSON.stringify({ ok: true, host })),
      () => console.log(JSON.stringify({ ok: false })),
    );
  } else superviseIroh(() => spawn(executable, ['serve', '--state-dir', state, '--port', port, ...(relay ? ['--relay', relay] : [])],
    { windowsHide: true, stdio: 'pipe' }));
}

function readyMessage(message: { type?: unknown; endpointId?: unknown; relayUrl?: unknown; customRelay?: unknown },
  configured?: string): IrohEndpoint | undefined {
  if (message?.type !== 'ready') return undefined;
  if (typeof message.endpointId !== 'string' || !/^[0-9a-f]{64}$/i.test(message.endpointId)) return undefined;
  const endpointId = message.endpointId.toLowerCase();
  if (configured) {
    if (message.customRelay !== true || message.relayUrl !== configured) return undefined;
    return { endpointId, relayUrl: configured, customRelay: true };
  }
  if (message.customRelay !== undefined) return undefined;
  if (typeof message.relayUrl === 'string' && /^https:\/\/[^\s]+$/i.test(message.relayUrl) && message.relayUrl.length <= 240) {
    try {
      const url = new URL(message.relayUrl);
      if (url.protocol === 'https:' && !url.username && !url.password && !url.hash && !url.search) {
        return { endpointId, relayUrl: message.relayUrl };
      }
    } catch { /* endpoint discovery can use the endpoint ID by itself */ }
  }
  return { endpointId };
}

function endSupervisor(child: ChildProcessWithoutNullStreams) {
  child.stdin.end();
  const force = setTimeout(() => child.kill(), 2000);
  force.unref();
  child.once('close', () => clearTimeout(force));
}

export class IrohSidecar {
  readonly #state: string;
  readonly #port: number;
  readonly #launch: LaunchIroh;
  #child?: ChildProcessWithoutNullStreams;
  #startup?: NodeJS.Timeout;
  #retry?: NodeJS.Timeout;
  #retryDelay = 5000;
  #stopped = false;
  #endpoint?: IrohEndpoint;

  constructor(state: string, port: number, launch: LaunchIroh) {
    this.#state = state;
    this.#port = port;
    this.#launch = launch;
  }

  get endpoint() { return this.#endpoint; }

  start() {
    if (this.#stopped || this.#child) return;
    let relay: string | undefined;
    try { relay = configuredRelay(this.#state); }
    catch {
      console.error(`Iroh 中继配置无效或无法读取。${localAccess}`);
      return;
    }
    let child;
    try {
      mkdirSync(this.#state, { recursive: true, mode: 0o700 });
      child = this.#launch(this.#state, this.#port, relay);
    } catch (error) {
      console.error(`Iroh 无法启动（${(error as NodeJS.ErrnoException).code ?? '启动失败'}）。${localAccess}`);
      return;
    }
    this.#child = child;
    let buffered = '';
    let reason: string | undefined;
    let retry = true;
    const launchFailed = (code: string | undefined) => {
      retry = code !== 'ENOENT' && code !== 'EACCES';
      reason = code === 'ENOENT' ? '找不到 dist/clover-iroh.exe' : `组件启动失败（${code ?? '未知错误'}）`;
    };
    child.stdin.on('error', () => { /* the child can close stdin before it exits */ });
    child.stderr.resume();
    child.stdout.setEncoding('utf8');
    child.stdout.on('data', (chunk: string) => {
      if (this.#stopped || reason) return;
      const lines = (buffered + chunk).split('\n');
      buffered = lines.pop() ?? '';
      if (buffered.length > 8192) {
        reason = '组件输出不符合约定';
        endSupervisor(child);
        return;
      }
      for (const line of lines) {
        if (line.length > 8192) continue;
        let message;
        try { message = JSON.parse(line); } catch { continue; }
        if (message?.type === 'launchError') {
          launchFailed(typeof message.code === 'string' ? message.code : undefined);
          return;
        }
        const endpoint = readyMessage(message, relay);
        if (!endpoint) continue;
        const wasReady = this.#endpoint !== undefined;
        this.#endpoint = endpoint;
        this.#retryDelay = 5000;
        clearTimeout(this.#startup);
        if (!wasReady) console.log(endpoint.customRelay
          ? `Iroh 外网入口已启动，自建中继 ${new URL(endpoint.relayUrl!).hostname} 已配置。`
          : endpoint.relayUrl
          ? `Iroh 外网入口已就绪（${new URL(endpoint.relayUrl).hostname}）。输入 pair-remote 可生成外网首次配对码。`
          : `Iroh 已启动，暂未报告中继。可尝试端点发现，${localAccess}`);
      }
    });
    child.once('error', (error: NodeJS.ErrnoException) => launchFailed(error.code));
    child.once('close', (code, signal) => {
      this.#child = undefined;
      this.#endpoint = undefined;
      clearTimeout(this.#startup);
      if (this.#stopped) return;
      const detail = reason ?? `组件已退出：${signal ?? code ?? '未知状态'}`;
      console.error(`Iroh ${detail}。${localAccess}${retry ? ' 稍后自动重试。' : ''}`);
      if (retry) {
        this.#retry = setTimeout(() => this.start(), this.#retryDelay);
        this.#retryDelay = Math.min(this.#retryDelay * 2, 60000);
      }
    });
    this.#startup = setTimeout(() => {
      reason = '启动超时，请检查外网或中继连通性';
      endSupervisor(child);
    }, 20000);
  }

  stop() {
    this.#stopped = true;
    this.#endpoint = undefined;
    clearTimeout(this.#startup);
    clearTimeout(this.#retry);
    if (this.#child) endSupervisor(this.#child);
  }
}
