import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdir, mkdtemp, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { request } from 'node:https';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { Identity } from '../server/identity.ts';
import { project } from '../server/projects.ts';
import { lanHost, phoneKey } from '../server/test/pairing-fixture.ts';

const root = await mkdtemp(path.join(tmpdir(), 'clover-qoder-scope-'));
const args = process.argv.slice(2);
const executable = path.resolve(args.find(value => !value.startsWith('--')) ??
  fileURLToPath(new URL('../dist/CloverTap-Desktop/libexec/CloverTapBridge.exe', import.meta.url)));
const state = path.join(root, 'state');
const home = path.join(root, 'qoder');
const codex = path.join(root, 'codex');
let host = lanHost();
const clients = [];

async function freePort() {
  const listener = createServer();
  await new Promise((resolve, reject) => listener.once('error', reject).listen(0, '127.0.0.1', resolve));
  const { port } = listener.address();
  await new Promise(resolve => listener.close(resolve));
  return port;
}

async function flutterScope(bridgeFixture) {
  const sdk = process.env.FLUTTER_ROOT;
  if (!sdk) throw new Error('Set FLUTTER_ROOT to the Flutter SDK before using --flutter.');
  if (path.basename(path.dirname(executable)).toLowerCase() !== 'libexec' ||
      path.basename(executable).toLowerCase() !== 'clovertapbridge.exe') {
    throw new Error('--flutter requires the built app path ending in libexec/CloverTapBridge.exe.');
  }
  const fixture = path.join(root, 'flutter-scope-fixture.json');
  await writeFile(fixture, JSON.stringify({ ...bridgeFixture, state, codex,
    programDir: path.dirname(path.dirname(executable)), port: await freePort() }));
  const flutter = spawn(path.join(sdk, 'bin', 'cache', 'dart-sdk', 'bin', 'dart.exe'),
    [path.join(sdk, 'bin', 'cache', 'flutter_tools.snapshot'), '--no-version-check',
      'test', '--no-pub', 'test/qoder_scope_e2e_test.dart'], {
      cwd: fileURLToPath(new URL('./flutter/', import.meta.url)), stdio: 'inherit', windowsHide: true,
      env: { ...process.env, CLOVERTAP_QODER_SCOPE_FIXTURE: fixture, FLUTTER_SUPPRESS_ANALYTICS: 'true' },
    });
  const exit = await new Promise((resolve, reject) => flutter.once('error', reject).once('close', resolve));
  assert.equal(exit, 0, 'Flutter live Qoder scope regression failed');
}

async function bridge() {
  const port = await freePort();
  const child = spawn(executable, ['--port', String(port), '--state-dir', state, '--codex-home', codex], {
    windowsHide: true, stdio: 'pipe',
  });
  child.stderr.resume();
  const closed = new Promise(resolve => child.once('close', resolve));
  const pending = new Map();
  const lines = createInterface({ input: child.stdout });
  lines.on('line', line => {
    const reply = JSON.parse(line);
    pending.get(reply.id)?.(reply);
  });
  let sequence = 0;
  const result = {
    port,
    async call(op, values = {}) {
      const id = ++sequence;
      let timer;
      try {
        const received = new Promise((resolve, reject) => {
          pending.set(id, resolve);
          timer = setTimeout(() => reject(new Error('No bridge response for ' + op)), 40_000);
        });
        child.stdin.write(JSON.stringify({ id, op, ...values }) + '\n');
        const reply = await received;
        if (reply.error) throw new Error(reply.error);
        return reply.data;
      } finally { clearTimeout(timer); pending.delete(id); }
    },
    async stop() {
      if (child.exitCode === null) child.stdin.end(JSON.stringify({ id: 0, op: 'quit' }) + '\n');
      await closed;
      lines.close();
    },
  };
  clients.push(result);
  return result;
}

try {
  const projects = Array.from({ length: 9 }, (_, index) => path.join(root, 'qoder-project-' + index));
  const global = Array.from({ length: 6 }, (_, index) => path.join(root, 'other-tool-' + index));
  const removed = projects[0];
  await Promise.all([state, codex, ...global, ...projects.slice(1)].map(dir => mkdir(dir)));
  for (const [index, folder] of projects.entries()) {
    const bucket = path.join(home, 'projects', 'fixture-' + index);
    await mkdir(bucket, { recursive: true });
    const sessionId = 'qoder-' + index;
    const rows = [
      { type: 'workspace-directories', sessionId, directories: [folder] },
      { type: 'user', sessionId, cwd: folder, message: { role: 'user', content: 'Synthetic Qoder history' } },
    ];
    await writeFile(path.join(bucket, sessionId + '.jsonl'), rows.map(row => JSON.stringify(row)).join('\n') + '\n');
  }
  const old = { id: 'qoder', enabled: true, home, projectMode: 'discovered' };
  const rootsFile = path.join(state, 'projects.json');
  const toolsFile = path.join(state, 'tools.json');
  const roots = JSON.stringify({ roots: global });
  await writeFile(rootsFile, roots);
  const oldTools = JSON.stringify({ version: 1, tools: [old] });
  await writeFile(toolsFile, oldTools);
  const identity = new Identity(state);
  const token = identity.pair(phoneKey().proof(JSON.parse(identity.invite(['https://' + host + ':47831']))), 'lan');
  assert(token);
  const phoneFile = path.join(state, 'phone.json');
  const pairing = async () => JSON.parse(await readFile(phoneFile, 'utf8')).devices
    .map(({ id, tokenDigest, permissions }) => ({ id, tokenDigest, permissions }));
  const originalPairing = await pairing();
  if (args.includes('--flutter')) {
    const rootPath = await realpath(root);
    await flutterScope({ token, cert: identity.cert,
      selectedId: project(path.join(rootPath, path.basename(removed))).id,
      otherId: project(await realpath(projects[1])).id });
    assert.deepEqual(await pairing(), originalPairing);
    assert.equal(await readFile(rootsFile, 'utf8'), roots);
    // Reset only this disposable fixture for the separate competing-writers checks.
    await writeFile(toolsFile, oldTools);
  }
  const primary = await bridge();
  const initial = await primary.call('init');
  assert.equal(initial.valid, true);
  for (let attempt = 0; attempt < 45; attempt++) {
    const info = await primary.call('info');
    if (info.lanUrls.length) {
      host = new URL(info.lanUrls[0]).hostname;
      break;
    }
    await delay(250);
  }
  const api = (route) => new Promise((resolve, reject) => {
    const req = request({ host, port: primary.port, path: route, ca: identity.cert, checkServerIdentity: () => undefined,
      signal: AbortSignal.timeout(1700),
      agent: false, headers: { Authorization: 'Bearer ' + token } }, (response) => {
      let text = '';
      response.setEncoding('utf8').on('data', part => { text += part; });
      response.on('end', () => resolve({ status: response.statusCode, data: JSON.parse(text) }));
    });
    req.setTimeout(1700, () => req.destroy(new Error('HTTPS request timed out')));
    req.once('error', reject).end();
  });
  async function waitForSessions(count) {
    let last;
    for (let attempt = 0; attempt < 45; attempt++) {
      const response = await api('/v2/sessions').catch(error => { last = error.code ?? error.message; });
      if (response?.status === 200 && response.data.sessions.length === count) return response.data.sessions;
      if (response) last = { status: response.status, sessions: response.data.sessions?.length };
      await delay(250);
    }
    const service = await primary.call('info');
    assert.fail('Timed out waiting for ' + count + ' authorized session(s): ' +
      JSON.stringify({ last, running: service.running, fault: service.fault }));
  }
  await waitForSessions(9);
  console.log('Paired HTTPS initially lists all 9 synthetic Qoder sessions.');
  const preview = await primary.call('preview', { tool: old, summaryOnly: true });
  assert.equal(preview.projects.length, 9);
  assert.equal(preview.sharedProjects.length, 6);
  assert(preview.sharedProjects.every(item => !preview.projects.some(candidate => candidate.id === item.id)));
  const archived = preview.projects.find(item => item.root.toLowerCase() === removed.toLowerCase());
  assert(archived);
  // The old Flutter selection submitted the six invisible global IDs and then the visible choice.
  const contaminated = [...preview.sharedProjects.map(item => item.id), archived.id];
  await assert.rejects(primary.call('configureTool', { tool: { ...old, projectIds: contaminated },
    revision: initial.revision, previewToken: preview.previewToken }), /所选项目已变化/);
  assert.equal(await readFile(toolsFile, 'utf8'), oldTools);
  assert.equal(preview.scopeProjects.length, 9);
  assert.deepEqual(new Set(preview.scopeProjects.map(item => item.id)), new Set(preview.projects.map(item => item.id)));
  // A different source checked in the same bridge must not invalidate this reviewed choice.
  await primary.call('preview', { tool: { id: 'codex', home: codex }, summaryOnly: true });
  const scoped = await primary.call('configureTool', { tool: { ...old, projectIds: [archived.id] },
    revision: initial.revision, previewToken: preview.previewToken });
  assert.deepEqual(scoped.tools[0].projectIds, [archived.id]);
  const sessions = await waitForSessions(1);
  assert.equal(sessions[0].id, 'qoder-0');
  assert.equal((await api('/v2/sessions/qoder/' + archived.id + '/qoder-0')).status, 200);
  const other = project(await realpath(projects[1])).id;
  for (const suffix of ['', '/activity', '/directory']) {
    assert.equal((await api('/v2/sessions/qoder/' + other + '/qoder-1' + suffix)).status, 404);
  }
  assert.equal(await readFile(rootsFile, 'utf8'), roots);
  const second = await bridge();
  const secondaryState = await second.call('refresh');
  assert.equal(secondaryState.revision, scoped.revision);
  const [one, two] = await Promise.all([primary, second].map(client =>
    client.call('preview', { tool: old, summaryOnly: true })));
  const competing = await Promise.allSettled([
    primary.call('configureTool', { tool: { ...old, projectIds: [other] }, revision: scoped.revision, previewToken: one.previewToken }),
    second.call('configureTool', { tool: { ...old, projectIds: [] }, revision: scoped.revision, previewToken: two.previewToken }),
  ]);
  assert.equal(competing.filter(item => item.status === 'fulfilled').length, 1);
  assert.match(competing.find(item => item.status === 'rejected').reason.message, /配置已在其他窗口更改|来源或共享目录已经变化/);
  assert.equal(await readFile(rootsFile, 'utf8'), roots);
  if (competing[0].status === 'rejected') {
    await primary.call('stop');
    await primary.call('refresh');
    await primary.call('start');
  }
  await waitForSessions(competing[0].status === 'fulfilled' ? 1 : 0);
  assert.equal((await api('/v2/device')).status, 200);
  assert.deepEqual(await pairing(), originalPairing);
  console.log('Passed Qoder scope regression, deleted directory history, unrelated preview isolation, same-pairing HTTPS, and simultaneous bridge writers.');
} finally {
  await Promise.all(clients.map(client => client.stop()));
  assert.equal(path.dirname(path.resolve(root)), path.resolve(tmpdir()));
  assert(path.basename(root).startsWith('clover-qoder-scope-'));
  await rm(root, { recursive: true, force: true });
}
