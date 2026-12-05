import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';

const requestedId = process.argv[2];
if (!requestedId || !/^[\w-]{1,128}$/.test(requestedId)) {
  console.error('用法：node probe-app-server.ts <桌面已打开的既有会话 ID>');
  process.exit(1);
}

async function probe(name: string, args: string[]) {
  const child = spawn(process.env.CODEX_EXECUTABLE || 'codex.exe', ['app-server', ...args], {
    stdio: ['pipe', 'pipe', 'ignore'], windowsHide: true,
  });
  const lines = createInterface({ input: child.stdout });
  const pending = new Map<number, (value: any) => void>();
  let id = 0;
  let stopped = false;
  const stop = () => {
    stopped = true;
    for (const resolve of pending.values()) resolve(undefined);
    pending.clear();
  };
  child.on('error', stop);
  child.on('close', stop);
  child.stdin.on('error', stop);
  lines.on('line', (line) => {
    try {
      const answer = JSON.parse(line);
      pending.get(answer.id)?.(answer.result);
    } catch { /* transport may close without a response */ }
  });
  const call = (method: string, params?: object) => new Promise<any>((resolve) => {
    if (stopped) return resolve(undefined);
    const requestId = ++id;
    const timer = setTimeout(() => pending.get(requestId)?.(undefined), 6000);
    pending.set(requestId, (value) => {
      clearTimeout(timer);
      pending.delete(requestId);
      resolve(value);
    });
    child.stdin.write(`${JSON.stringify({ id: requestId, method, params })}\n`);
  });
  try {
    const initialization = await call('initialize', {
      clientInfo: { name: 'agent_monitor_probe', version: '0.1.0' },
    });
    if (!initialization) return { transport: name, connected: false };
    child.stdin.write('{"method":"initialized"}\n');
    const [listed, loaded, read] = await Promise.all([
      call('thread/list', { limit: 100 }), call('thread/loaded/list', { limit: 100 }),
      call('thread/read', { threadId: requestedId, includeTurns: true }),
    ]);
    const thread = read?.thread;
    const turns = Array.isArray(thread?.turns) ? thread.turns : [];
    const publicReplies = turns.flatMap((turn: any) => Array.isArray(turn.items) ? turn.items : [])
      .filter((item: any) => item.type === 'agentMessage').length;
    return { transport: name, connected: true, listed: listed?.data?.some((item: any) => item.id === requestedId) ?? false,
      loaded: loaded?.data?.includes(requestedId) ?? false, sameThread: thread?.id === requestedId,
      runtimeStatus: thread?.status?.type ?? null, turns: turns.length, publicReplies };
  } finally {
    lines.close();
    child.stdin.end();
    child.kill();
  }
}

for (const [name, args] of [['desktop-control', ['proxy']], ['independent-stdio', ['--listen', 'stdio://']]] as const) {
  console.log(JSON.stringify(await probe(name, [...args])));
}
