import { createHash } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import type { RemoteExchange } from './codex-followup.ts';

export type SavedExchange = RemoteExchange & { savedAt: string };

export function historyScope(project: string, thread: string, rollout: string) {
  const file = path.resolve(rollout);
  return createHash('sha256').update(JSON.stringify([project, thread,
    process.platform === 'win32' ? file.toLowerCase() : file])).digest('hex');
}

// Desktop-held sessions cannot accept native history writes. Store each completed
// question/answer pair atomically under the same account that owns the service.
export class RemoteHistory {
  readonly #db: DatabaseSync;
  readonly #select;
  readonly #insert;
  readonly #version;
  readonly #cache = new Map<string, SavedExchange[]>();
  #dataVersion?: number;

  constructor(state: string) {
    const dir = path.join(state, 'remote-history');
    mkdirSync(dir, { recursive: true, mode: 0o700 });
    this.#db = new DatabaseSync(path.join(dir, 'exchanges.sqlite'));
    this.#db.exec(`PRAGMA busy_timeout=3000;
      CREATE TABLE IF NOT EXISTS exchanges (
        scope TEXT NOT NULL, clientUserMessageId TEXT NOT NULL, turnId TEXT NOT NULL,
        text TEXT NOT NULL, answer TEXT NOT NULL, savedAt TEXT NOT NULL,
        UNIQUE(scope, clientUserMessageId)
      )`);
    this.#select = this.#db.prepare('SELECT turnId,clientUserMessageId,text,answer,savedAt FROM exchanges WHERE scope=? ORDER BY rowid');
    this.#insert = this.#db.prepare('INSERT INTO exchanges(scope,clientUserMessageId,turnId,text,answer,savedAt) VALUES(?,?,?,?,?,?) ON CONFLICT(scope,clientUserMessageId) DO NOTHING');
    this.#version = this.#db.prepare('PRAGMA data_version');
  }

  refresh() {
    const version = Number(this.#version.get()!.data_version);
    if (version !== this.#dataVersion) this.#cache.clear();
    this.#dataVersion = version;
  }

  list(scope: string): readonly SavedExchange[] {
    let rows = this.#cache.get(scope);
    if (!rows) {
      rows = this.#select.all(scope) as SavedExchange[];
      this.#cache.set(scope, rows);
    }
    return rows;
  }

  save(scope: string, exchange: RemoteExchange) {
    const { turnId, clientUserMessageId, text, answer } = exchange;
    const { changes } = this.#insert.run(scope, clientUserMessageId, turnId, text, answer, new Date().toISOString());
    this.#cache.delete(scope);
    if (!changes) {
      const saved = this.list(scope).find(row => row.clientUserMessageId === clientUserMessageId);
      if (saved?.turnId !== turnId || saved.text !== text || saved.answer !== answer) throw new Error('Conflicting saved exchange');
    }
  }

  close() { this.#db.close(); }
}
