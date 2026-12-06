import { createHash, randomUUID } from 'node:crypto';

export type InteractionRequest = {
  method: string;
  requestId: number | string;
  params: Record<string, unknown>;
  reply: (response: object) => void;
  decline: () => void;
  canApprove: boolean;
  fileChanges?: () => unknown;
};
type Question = { id: string; header: string; text: string; freeText: boolean; options: { label: string; description: string }[] };
type Details =
  { kind: 'questions'; blocking: boolean; questions: Question[] } |
  { kind: 'command'; command: string; cwd: string; reason?: string; permissions?: string; canApprove: boolean; rejectDecision: 'decline' | 'cancel' } |
  { kind: 'file'; changes: { path: string; diff: string; operation: string; moveTo?: string }[]; reason?: string; grantRoot?: string; canApprove: boolean } |
  { kind: 'permissions'; cwd: string; reason?: string; permissions: string; canApprove: false };
type Pending = {
  view: Details & { id: string; turnId: string; itemId: string; expiresAt?: number };
  scope: string;
  grant: object;
  requestId: number | string;
  active: () => boolean;
  response: (value: object) => void;
  decline: () => void;
  fileChanges?: () => unknown;
  state: 'pending' | 'submitted' | 'resolved' | 'closed';
  responseDigest?: string;
};

function text(value: unknown, limit: number) {
  return typeof value === 'string' && value.length > 0 && value.length <= limit && value.isWellFormed()
    ? value : undefined;
}
function obj(value: unknown) {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : undefined;
}
const PATH_CONTROL = /[\p{Cc}\p{Cf}]/u;

function reviewedChanges(raw: unknown) {
  const values: Extract<Details, { kind: 'file' }>['changes'] = [];
  if (!Array.isArray(raw) || !raw.length || raw.length > 12) return values;
  let combinedLength = 0;
  for (const row of raw) {
    const change = obj(row);
    const target = text(change?.path, 2048), diff = text(change?.diff, 12_000);
    const kind = obj(change?.kind), operation = kind?.type;
    const moveTo = text(kind?.move_path, 2048);
    if (!target || !diff || typeof operation !== 'string' || !['add', 'delete', 'update'].includes(operation) ||
        (kind?.move_path != null && (!moveTo || PATH_CONTROL.test(moveTo))) || PATH_CONTROL.test(target)) return [];
    combinedLength += target.length + diff.length + (moveTo?.length ?? 0);
    if (combinedLength > 24_000) return [];
    values.push({ path: target, diff, operation, moveTo });
  }
  return values;
}

function describe(request: InteractionRequest): Details | undefined {
  const p = request.params;
  if (request.method === 'item/commandExecution/requestApproval' && (!p.kind || p.kind === 'command')) {
    const command = text(p.command, 8192), cwd = text(p.cwd, 2048);
    if (!command || !cwd || p.networkApprovalContext != null) return;
    const offered = Array.isArray(p.availableDecisions) ? p.availableDecisions : ['accept', 'decline'];
    const rejectDecision = offered.includes('decline') ? 'decline' : offered.includes('cancel') ? 'cancel' : undefined;
    if (!rejectDecision) return;
    const permissions = p.additionalPermissions == null ? undefined : JSON.stringify(p.additionalPermissions);
    if (permissions && permissions.length > 8192) return;
    const reason = p.reason == null ? undefined : text(p.reason, 8192);
    if (p.reason != null && !reason) return;
    return { kind: 'command', command, cwd, reason, permissions, rejectDecision,
      canApprove: request.canApprove && offered.includes('accept') };
  }
  if (request.method === 'item/fileChange/requestApproval') {
    const changes = reviewedChanges(request.fileChanges?.());
    const grantRoot = p.grantRoot == null ? undefined : text(p.grantRoot, 2048);
    return { kind: 'file', changes, reason: text(p.reason, 4096), grantRoot,
      canApprove: request.canApprove && changes.length > 0 && p.grantRoot == null };
  }
  if (request.method === 'item/permissions/requestApproval') {
    const profile = obj(p.permissions);
    const permissions = profile ? text(JSON.stringify(profile), 8192) : undefined;
    const cwd = text(p.cwd, 2048);
    if (!cwd || !permissions) return;
    return { kind: 'permissions', cwd, permissions, reason: text(p.reason, 4096), canApprove: false };
  }
  if (request.method !== 'item/tool/requestUserInput' || !Array.isArray(p.questions) ||
      p.questions.length < 1 || p.questions.length > 8) return;
  const questions: Question[] = [];
  for (const raw of p.questions) {
    const entry = obj(raw);
    if (!entry || entry.isSecret !== false) return;
    const id = text(entry.id, 128), header = text(entry.header, 200) ?? '', content = text(entry.question, 2048);
    if (!id || !content || questions.some(q => q.id === id)) return;
    const options: Question['options'] = [];
    if (entry.options != null && (!Array.isArray(entry.options) || entry.options.length > 12)) return;
    for (const rawOption of Array.isArray(entry.options) ? entry.options : []) {
      const option = obj(rawOption), label = text(option?.label, 256), description = text(option?.description, 2048) ?? '';
      if (!label || options.some(o => o.label === label)) return;
      options.push({ label, description });
    }
    questions.push({ id, header, text: content, options, freeText: entry.isOther === true || !options.length });
  }
  return { kind: 'questions', blocking: p.isBlocking === true, questions };
}

function decision(details: Details, body: Record<string, unknown>): object | undefined {
  if (details.kind !== 'questions') {
    if (Object.keys(body).length !== 2) return;
    if (body.decision === 'decline') {
      if (details.kind === 'permissions') return { permissions: {}, scope: 'turn' };
      return { decision: details.kind === 'command' ? details.rejectDecision : 'decline' };
    }
    if (body.decision === 'accept' && details.canApprove) return { decision: 'accept' };
    return;
  }
  const input = obj(body.answers);
  if (!input || Object.keys(input).length !== details.questions.length || Object.keys(body).length !== 2) return;
  const answers: Record<string, { answers: string[] }> = Object.create(null);
  for (const question of details.questions) {
    if (!Object.hasOwn(input, question.id)) return;
    const answer = text(input[question.id], 2048);
    if (!answer?.trim() || !question.freeText && !question.options.some(option => option.label === answer)) return;
    answers[question.id] = { answers: [answer] };
  }
  return { answers };
}

export class CodexInteractions {
  readonly #records = new Map<string, Pending>();

  show(scope: string, grant: object, turnId: string, request: InteractionRequest, active: () => boolean): boolean {
    const details = describe(request), itemId = text(request.params.itemId, 128);
    if (!details || !itemId || !active()) return false;
    if (this.#records.size >= 128) {
      const oldestClosed = [...this.#records].find(([, item]) => item.state === "closed" || item.state === "resolved");
      if (!oldestClosed) return false;
      this.#records.delete(oldestClosed[0]);
    }
    const id = randomUUID();
    const timeout = request.params.autoResolutionMs;
    const expiresAt = details.kind === "questions" && !details.blocking &&
      typeof timeout === "number" && Number.isSafeInteger(timeout) && timeout > 0 ? Date.now() + timeout : undefined;
    const entry: Pending = { view: { ...details, id, turnId, itemId, expiresAt },
      scope, grant, requestId: request.requestId, active, response: request.reply, decline: request.decline,
      fileChanges: request.fileChanges,
      state: 'pending' };
    this.#records.set(id, entry);
    return true;
  }

  #close(id: string, sendDecline: boolean, resolved = false) {
    const entry = this.#records.get(id);
    if (!entry || entry.state === 'closed' || entry.state === 'resolved') return;
    const pending = entry.state === 'pending';
    entry.state = resolved && !pending ? 'resolved' : 'closed';
    if (sendDecline && pending) {
      try { entry.decline(); } catch { /* Native transport closed. */ }
    }
    setTimeout(() => this.#records.delete(id), 300_000).unref();
  }

  resolved(scope: string, grant: object, turnId: string | undefined, requestId?: number | string) {
    for (const [id, item] of this.#records) {
      if (item.scope === scope && item.grant === grant && (!turnId || item.view.turnId === turnId) &&
          (requestId === undefined || requestId === item.requestId)) this.#close(id, false, requestId !== undefined);
    }
  }

  retireRevoked() {
    for (const [id, item] of this.#records) {
      if (item.state === 'pending' && !item.active()) this.#close(id, true);
    }
  }

  list(scope: string, grant: object) {
    this.retireRevoked();
    return Array.from(this.#records.values())
      .filter(row => row.scope === scope && row.grant === grant && row.active() && row.state === 'pending')
      .map(row => row.view);
  }

  reply(scope: string, grant: object, body: Record<string, unknown>, statusOnly = false) {
    this.retireRevoked();
    const id = typeof body.id === 'string' ? body.id : undefined;
    const entry = id ? this.#records.get(id) : undefined;
    if (!entry || entry.scope !== scope || entry.grant !== grant || !entry.active()) return { error: 'interaction_missing' };
    if (statusOnly) return { status: entry.state };
    if (entry.state === 'pending' && body.decision === 'accept' && entry.view.kind === 'file' &&
        JSON.stringify(reviewedChanges(entry.fileChanges?.())) !== JSON.stringify(entry.view.changes)) {
      return { error: 'interaction_changed' };
    }
    const response = decision(entry.view, body);
    if (!response) return { error: 'interaction_invalid' };
    const digest = createHash('sha256').update(JSON.stringify(response)).digest('hex');
    if (entry.state !== 'pending') {
      return entry.responseDigest === digest ? { status: entry.state } : { error: 'interaction_closed' };
    }
    entry.state = 'submitted';
    entry.responseDigest = digest;
    try { entry.response(response); }
    catch { this.#close(entry.view.id, false); return { status: 'closed' }; }
    return { status: 'submitted' };
  }
}
