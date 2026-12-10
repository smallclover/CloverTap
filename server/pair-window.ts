import { spawn } from 'node:child_process';
import { existsSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode-terminal/vendor/QRCode/index.js';
import correction from 'qrcode-terminal/vendor/QRCode/QRErrorCorrectLevel.js';
type PairWindowOptions = { language?: string; issue: () => string | undefined; update: (code: string) => string | undefined; cancel: (code: string) => void; snapshotPath?: string; stateDirectory?: string };
type PairWindow = { setLanguage: (language: string) => void; show: () => void; close: () => void };
let activeWindow: PairWindow | undefined;

export function remoteQrModules(invite: string): string {
  const qr = new QRCode(-1, correction.M);
  qr.addData(invite);
  qr.make();
  return qr.modules.map((row: boolean[]) => row.map((dark) => dark ? '1' : '0').join('')).join('');
}

function privateSnapshot(candidate?: string) {
  if (!candidate) return;
  const resolved = path.resolve(candidate);
  const inside = path.relative(tmpdir(), resolved);
  // Only create a new file directly inside the interactive user's temp directory.
  if (path.dirname(inside) === '.' && /^CloverTap-Remote-[\w-]+\.png$/i.test(inside) && !existsSync(resolved))
    return resolved;
}

export function openPairWindow(options: PairWindowOptions): PairWindow {
  if (activeWindow) {
    activeWindow.show();
    return activeWindow;
  }
  if (process.platform !== 'win32') throw new Error('手机配对窗口需要 Windows 桌面。');
  const script = fileURLToPath(new URL('./pair-window.cs', import.meta.url));
  const snapshot = privateSnapshot(options.snapshotPath);
  const ps = path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const command = "$ErrorActionPreference='Stop'; Add-Type -Path $env:CLOVERTAP_PAIR_SOURCE -ReferencedAssemblies System.Windows.Forms,System.Drawing,System.Web.Extensions; [CloverPairWindow]::Run()";
  // The command, arguments and environment never contain an invitation. Only this
  // child's anonymous pipes can request a code or receive its rendered matrix.
  const child = spawn(ps, ['-NoProfile', '-NonInteractive', '-STA', '-WindowStyle', 'Hidden', '-Command', command], {
    windowsHide: true,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, CLOVERTAP_UI_LANGUAGE: options.language ?? '', CLOVERTAP_PAIR_SOURCE: script, CLOVERTAP_PAIR_SNAPSHOT: snapshot ?? '', CLOVERTAP_PAIR_STATE: options.stateDirectory ?? '' },
  });
  let receivedSnapshot = false;
  let closing = false;
  let activeCode: string | undefined;
  let expiration = 0;
  let rendered: string | undefined;
  const cancel = () => {
    if (activeCode) options.cancel(activeCode);
    activeCode = rendered = undefined;
  };
  const send = (line: string) => {
    if (child.stdin.writable && !child.stdin.destroyed) child.stdin.write(line + '\n');
  };
  child.stdin.on('error', () => { /* The panel may already have closed. */ });
  child.stderr.resume();
  const commands = createInterface({ input: child.stdout });
  commands.on('line', (line) => {
    if (line === 'snapshot') { receivedSnapshot = true; return; }
    if (closing) return;
    if (line === 'cancel') { cancel(); return; }
    if (line !== 'issue' && line !== 'update') return;
    try {
      if (line === 'issue') {
        cancel();
        expiration = Date.now() + 300_000;
      }
      const invite = line === 'issue' ? options.issue() : activeCode && options.update(activeCode);
      if (!invite) {
        rendered = undefined;
        send(line === 'issue' ? 'wait' : 'offline');
        return;
      }
      if (invite === rendered) { send('same'); return; }
      const issued = JSON.parse(invite);
      if (issued.v !== 2 || !issued.code || !Array.isArray(issued.lanUrls) || !issued.iroh && !issued.lanUrls.length)
        throw new Error('Invalid invitation');
      activeCode = issued.code;
      const mode = issued.lanUrls.length ? issued.iroh ? 'both' : 'lan' : 'remote';
      const matrix = remoteQrModules(invite);
      rendered = invite;
      send('qr ' + expiration + ' ' + mode + ' ' + matrix);
    } catch {
      send('error');
    }
  });
  const panel = {
    setLanguage: (language: string) => { if (/^(zh|en|ja)$/.test(language)) send('language ' + language); },
    show: () => send('show'),
    close: () => { closing = true; cancel(); child.stdin.end(); },
  };
  activeWindow = panel;
  child.once('error', () => console.error('手机配对窗口启动失败，请确认 Windows 桌面和 PowerShell 可用。'));
  child.once('close', (code) => {
    cancel();
    if (activeWindow === panel) activeWindow = undefined;
    if (code) console.error('手机配对窗口已退出，输入 pair-window 可重新打开。');
    if (snapshot && receivedSnapshot) {
      try { rmSync(snapshot, { force: true }); } catch { /* The window also clears its snapshot. */ }
    }
  });
  return panel;
}
