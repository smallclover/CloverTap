import { spawn } from 'node:child_process';
import { existsSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode-terminal/vendor/QRCode/index.js';
import correction from 'qrcode-terminal/vendor/QRCode/QRErrorCorrectLevel.js';
import type { PairingScope } from './identity.ts';

type PairWindowOptions = { issue: (scope: PairingScope) => string | undefined; cancel: (code: string) => void; snapshotPath?: string };
type PairWindow = { show: () => void; close: () => void };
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

export function openRemotePairWindow(options: PairWindowOptions): PairWindow {
  if (activeWindow) {
    activeWindow.show();
    return activeWindow;
  }
  if (process.platform !== 'win32') throw new Error('远程扫码窗口需要 Windows 桌面。');
  const script = fileURLToPath(new URL('./pair-window.cs', import.meta.url));
  const snapshot = privateSnapshot(options.snapshotPath);
  const ps = path.join(process.env.SystemRoot ?? 'C:\\Windows', 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe');
  const command = "$ErrorActionPreference='Stop'; Add-Type -Path $env:CLOVERTAP_PAIR_SOURCE -ReferencedAssemblies System.Windows.Forms,System.Drawing; [CloverRemotePairWindow]::Run()";
  // The command, arguments and environment never contain an invitation. Only this
  // child's anonymous pipes can request a code or receive its rendered matrix.
  const child = spawn(ps, ['-NoProfile', '-NonInteractive', '-STA', '-WindowStyle', 'Hidden', '-Command', command], {
    windowsHide: true,
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, CLOVERTAP_PAIR_SOURCE: script, CLOVERTAP_PAIR_SNAPSHOT: snapshot ?? '' },
  });
  let receivedSnapshot = false;
  let closing = false;
  let activeCode: string | undefined;
  const cancel = () => {
    if (activeCode) options.cancel(activeCode);
    activeCode = undefined;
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
    if (line !== 'issue read' && line !== 'issue followup') return;
    try {
      cancel();
      const invite = options.issue(line === 'issue followup' ? 'followup' : 'read');
      if (!invite) { send('wait'); return; }
      const issued = JSON.parse(invite);
      if (issued.pairVia !== 'iroh' || !issued.iroh?.endpointId || !issued.code)
        throw new Error('Invalid remote invitation');
      activeCode = issued.code;
      send(`qr ${Date.now() + 300_000} ${remoteQrModules(invite)}`);
    } catch {
      send('error');
    }
  });
  const panel: PairWindow = {
    show: () => send('show'),
    close: () => { closing = true; cancel(); child.stdin.end(); },
  };
  activeWindow = panel;
  child.once('error', () => console.error('远程扫码窗口启动失败，请确认 Windows 桌面和 PowerShell 可用。'));
  child.once('close', (code) => {
    cancel();
    if (activeWindow === panel) activeWindow = undefined;
    if (code) console.error('远程扫码窗口已退出，输入 pair-window 可重新打开。');
    if (snapshot && receivedSnapshot) {
      try { rmSync(snapshot, { force: true }); } catch { /* The window also clears its snapshot. */ }
    }
  });
  return panel;
}
