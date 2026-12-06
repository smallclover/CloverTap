import assert from 'node:assert/strict';
import test from 'node:test';
import { CodexInteractions } from '../codex-interactions.ts';

test('only the originating authorized device can answer the native request once', () => {
  const pending = new CodexInteractions();
  const grant = {}, other = {};
  let authorized = true;
  const answered: object[] = [];
  let declined = 0;
  const request = {
    method: 'item/tool/requestUserInput', requestId: 5, canApprove: false,
    params: { itemId: 'item-1', isBlocking: false, questions: [
      { id: 'pick', question: 'Pick one', header: '', isSecret: false, isOther: false, options: [
        { label: 'one', description: 'First' }, { label: 'two', description: 'Second' },
      ] },
      { id: 'alias', question: 'Any alias', header: '', isSecret: false, isOther: true, options: [] },
    ] },
    reply: (value: object) => { answered.push(value); }, decline: () => { declined++; },
  };
  assert.equal(pending.show('scope', grant, 'native-turn', request, () => authorized), true);
  const [card] = pending.list('scope', grant);
  assert.equal(card.turnId, 'native-turn');
  assert.equal(card.expiresAt, undefined);
  assert.deepEqual(pending.list('scope', other), []);
  const answer = { id: card.id, answers: { pick: 'one', alias: 'human input' } };
  assert.deepEqual(pending.reply('different scope', grant, answer), { error: 'interaction_missing' });
  assert.deepEqual(pending.reply('scope', other, answer), { error: 'interaction_missing' });
  assert.deepEqual(pending.reply('scope', grant, { id: card.id, answers: { pick: 'wrong', alias: 'text' } }),
    { error: 'interaction_invalid' });
  assert.deepEqual(pending.reply('scope', grant, answer), { status: 'submitted' });
  assert.deepEqual(pending.reply('scope', grant, answer), { status: 'submitted' });
  pending.resolved('scope', grant, 'native-turn', 5);
  assert.deepEqual(pending.reply('scope', grant, answer), { status: 'resolved' });
  assert.equal(answered.length, 1);
  assert.equal(pending.show('scope', grant, 'next', {...request, requestId: 6}, () => authorized), true);
  authorized = false;
  pending.retireRevoked();
  assert.equal(declined, 1);
  assert.deepEqual(pending.list('scope', grant), []);
});

test('a verification-gated command and secret question cannot use this response channel', () => {
  const pending = new CodexInteractions();
  const grant = {};
  const replies: object[] = [];
  const connection = {
    requestId: 1, canApprove: false, reply: (row: object) => { replies.push(row); }, decline() {},
  };
  const command = {
    ...connection, method: 'item/commandExecution/requestApproval',
    params: {kind: 'command', itemId: 'command', command: 'Write-Output OK', cwd: 'C:\Test' },
  };
  assert.equal(pending.show('scope', grant, 'turn', {
    ...command, params: { ...command.params, kind: 'humanCommand' },
  }, () => true), false);
  assert.equal(pending.show('scope', grant, 'turn', {
    ...connection, method: 'item/tool/requestUserInput',
    params: { itemId: 'question', questions: [{ id: 'secret', isSecret: true }] },
  }, () => true), false);
  assert.equal(pending.show('scope', grant, 'turn', command, () => true), true);
  const [row] = pending.list('scope', grant);
  assert.deepEqual(pending.reply('scope', grant, {id: row.id, decision: 'accept'}), {error: 'interaction_invalid'});
  assert.deepEqual(pending.reply('scope', grant, {id: row.id, decision: 'decline'}), {status: 'submitted'});
  assert.deepEqual(replies, [{decision: 'decline'}]);
});

test('file approval is bound to the exact native patch and permission requests only offer refusal', () => {
  const pending = new CodexInteractions();
  const grant = {};
  const replies: object[] = [];
  let changes = [{ path: 'C:/Test/fixture.txt', kind: {type: 'update'}, diff: '+before' }];
  const connection = {
    requestId: 1, canApprove: true, reply: (row: object) => { replies.push(row); }, decline() {},
  };
  assert.equal(pending.show('scope', grant, 'turn', {
    ...connection, method: 'item/fileChange/requestApproval', params: {itemId: 'file'}, fileChanges: () => changes,
  }, () => true), true);
  const [file] = pending.list('scope', grant);
  assert.equal(file.kind, 'file');
  changes = [{ path: 'C:/Test/fixture.txt', kind: {type: 'update'}, diff: '+changed since review' }];
  assert.deepEqual(pending.reply('scope', grant, {id: file.id, decision: 'accept'}), {error: 'interaction_changed'});
  assert.deepEqual(pending.reply('scope', grant, {id: file.id, decision: 'decline'}), {status: 'submitted'});
  assert.equal(pending.show('scope', grant, 'turn', {
    ...connection, requestId: 2, method: 'item/fileChange/requestApproval',
    params: {itemId: 'stable-file'}, fileChanges: () => changes,
  }, () => true), true);
  const [stable] = pending.list('scope', grant);
  assert.deepEqual(pending.reply('scope', grant, {id: stable.id, decision: 'accept'}), {status: 'submitted'});
  assert.equal(pending.show('scope', grant, 'turn', {
    ...connection, requestId: 3, method: 'item/permissions/requestApproval',
    params: {itemId: 'permissions', cwd: 'C:\Test', permissions: {network: { enabled: true }}},
  }, () => true), true);
  const [permissions] = pending.list('scope', grant);
  assert.deepEqual(pending.reply('scope', grant, {id: permissions.id, decision: 'accept'}), {error: 'interaction_invalid'});
  assert.deepEqual(pending.reply('scope', grant, {id: permissions.id, decision: 'decline'}), {status: 'submitted'});
  assert.deepEqual(replies, [{decision:'decline'}, {decision:'accept'}, {permissions:{},scope:'turn'}]);
});
