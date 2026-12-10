import type { ReportedModel } from './models.ts';

export type SessionTitle = { title: string; titleKind?: 'untitled' | 'new' };

// Older clients display title. Newer clients localize only a generated placeholder.
export function sessionTitle(title: string | undefined, fallback: 'untitled' | 'new' = 'untitled'): SessionTitle {
  if (title !== undefined) return { title };
  return { title: fallback === 'new' ? '新会话' : '未命名会话', titleKind: fallback };
}

export type Status = 'unknown' | 'lastRunning' | 'running' | 'completed' | 'failed' | 'interrupted';
export type FollowupIssue = 'execution_failed' | 'interaction_required' | 'background_interaction_required' | 'outcome_unknown';
export type Content = { type: 'text'; text: string } | { type: 'image'; id: string; available: boolean };
export type Message = ReportedModel & { id: string; role: 'user' | 'assistant'; phase: 'request' | 'progress' | 'final'; text: string;
  content?: Content[]; clientUserMessageId?: string; desktopPreviewOffsets?: number[] };
export type Turn = ReportedModel & { id: string; order: number; status: Status; updatedAt: string; messages: Message[];
  followupIssue?: FollowupIssue };
export type VersionedTurn = Turn & { revision: number };
export type Update = { epoch: string; revision: number; reset: boolean; hasEarlier?: boolean; turns: Turn[] };
export type TurnActivity = Pick<Turn, 'id' | 'order' | 'status' | 'updatedAt' | 'followupIssue'>;

const pageSize = 12;

export function reportedStatus(turn: Pick<Turn, 'status' | 'followupIssue'>): Status {
  return turn.followupIssue === 'execution_failed' ? 'failed' : turn.status;
}

export function turnActivity(turns: TurnActivity[]) {
  return { turns: turns.slice(-50).map((turn) => ({ id: turn.id, order: turn.order, status: reportedStatus(turn),
    updatedAt: turn.updatedAt })) };
}

function publicTurn(turn: VersionedTurn): Turn {
  const { id, order, updatedAt, messages, modelId, modelFamily, modelSource, actualModelId, actualModelFamily, followupIssue } = turn;
  return { id, order, status: reportedStatus(turn), updatedAt, messages, modelId, modelFamily, modelSource,
    actualModelId, actualModelFamily, followupIssue };
}

export function turnDirectory(turns: Turn[], before?: number) {
  const upper = Math.min(before ?? turns.length, turns.length);
  const start = Math.max(0, upper - 25);
  return { next: start || null, turns: turns.slice(start, upper).reverse().map(({ id, order, messages }) => {
    const requests = messages.filter((item) => item.role === 'user');
    const first = requests.flatMap((item) => item.text.split(/\r?\n/)).find((line) => line.trim())?.trim().slice(0, 140);
    const images = requests.flatMap((item) => item.content ?? []).filter((part) => part.type === 'image').length;
    return { id, order, first, images };
  }) };
}

export function turnUpdate(history: { epoch: string; revision: number; turns: VersionedTurn[] },
  after?: string, before?: string, around?: string): Update | undefined {
  const { epoch, revision, turns } = history;
  if (around) {
    const target = turns.find((turn) => turn.id === around);
    if (!target) return undefined;
    const upper = target.order + 1;
    return { epoch, revision, reset: true, hasEarlier: upper > pageSize,
      turns: turns.slice(Math.max(0, upper - pageSize), upper).map(publicTurn) };
  }
  if (before) {
    const boundary = turns.find((turn) => turn.id === before);
    if (!boundary) return undefined;
    return { epoch, revision, reset: false, hasEarlier: boundary.order > pageSize,
      turns: turns.slice(Math.max(0, boundary.order - pageSize), boundary.order).map(publicTurn) };
  }
  const [sinceEpoch, sinceRevision, extra] = (after ?? '').split('.');
  if (extra === undefined && sinceEpoch === epoch && /^\d+$/.test(sinceRevision ?? '') &&
      Number(sinceRevision) <= revision) {
    const changed = turns.filter((turn) => turn.revision > Number(sinceRevision));
    if (changed.length <= 3 * pageSize) return { epoch, revision, reset: false, turns: changed.map(publicTurn) };
  }
  return { epoch, revision, reset: true, hasEarlier: turns.length > pageSize,
    turns: turns.slice(-pageSize).map(publicTurn) };
}
