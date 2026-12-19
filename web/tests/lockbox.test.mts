// Locked lists & tasks: encryption, sync records, unlock/lock, password change and reset.
import { storage } from './shim.mts';
const { getDB, actions, update } = await import('../src/lib/store.ts');
const L = await import('../src/lib/lockbox.ts');
const { project, buildTask, buildList, indexChildren, keyOf } = await import('../src/cloud/canonical.ts');
type Row = import('../src/cloud/canonical.ts').Row;

let fails = 0;
const ok = (cond: unknown, msg: string) => { if (cond) console.log('  ✓', msg); else { console.log('  ✗', msg); fails++; } };
const settle = () => new Promise(r => setTimeout(r, 50));
const opts = () => ({ tagIds: {} as Record<string, string>, tagNames: {} as Record<string, string>, includeManifest: true, newId: () => crypto.randomUUID(), storeTasks: L.storeForm });

// Data: a list we'll lock with two tasks, and a task we'll lock on its own.
const list = actions.addList('Secret plans', '#4A6B12');
const t1 = actions.addTask({ title: 'Surprise party for Asha', notes: 'Guest list in the shoebox', listId: list.id, when: 'anytime', dueDate: '2026-12-31', tags: ['family'],
  checklist: [{ id: 'c1', title: 'Book the hall', done: false }] });
const t2 = actions.addTask({ title: 'Ring for Meera', listId: list.id, priority: 3 });
const t3 = actions.addTask({ title: 'Bank details', notes: 'IFSC HDFC0001234, acct ends 9876', checklist: [{ id: 'c2', title: 'Update nominee', done: true }] });
const SECRETS = ['Surprise party', 'shoebox', 'Book the hall', 'Ring for Meera', 'HDFC0001234', 'Update nominee', 'family'];
const leaks = (s: string) => SECRETS.filter(x => s.includes(x));

console.log('Set password and lock');
await L.setPassword('correct horse 42', 'a horse');
L.lockList(list.id, true);
L.lockTask(t3.id, true);
await settle(); await settle();

const stored = storage.get('karma.db.v1')!;
ok(leaks(stored).length === 0, `localStorage holds no plain text of locked items (${leaks(stored).join(', ') || 'none'})`);
ok(stored.includes('Bank details'), 'a locked task keeps its title visible');
ok(!stored.includes('correct horse'), 'the password itself is never stored');

const P = project(getDB(), opts());
const recs = JSON.stringify([...P.values()]);
ok(leaks(recs).length === 0, `sync records hold no plain text (${leaks(recs).join(', ') || 'none'})`);
const r1 = P.get(keyOf('task', t1.id))!;
ok(r1.payload._replace === true && typeof r1.payload.sealed === 'string' && r1.payload.sealScope === 'list', 'list task record: _replace + sealed blob + scope');
ok(!('title' in r1.payload) && !('dueDate' in r1.payload), 'list task record has no title or date');
const r3 = P.get(keyOf('task', t3.id))!;
ok(r3.payload.title === 'Bank details' && r3.payload.notes === '' && r3.payload.sealScope === 'task', 'locked task record: title visible, notes blank, scope task');
ok(!P.has(keyOf('checklist_item', 'c1')) && !P.has(keyOf('checklist_item', 'c2')), 'no checklist records for locked tasks');
ok(String(r1.payload.sealed).startsWith('k1.') && String(r1.payload.sealed).split('.').length === 4, 'blob format k1.salt.iv.ct');

console.log('Unlocked in memory');
ok(getDB().tasks.find(t => t.id === t1.id)!.title === 'Surprise party for Asha', 'unlocked: content readable in memory');

console.log('Lock now');
await L.lockNow();
const mem = JSON.stringify(getDB().tasks);
ok(leaks(mem).length === 0, 'locked: no plain text left in memory');
ok(L.isHiddenTask(getDB().tasks.find(t => t.id === t1.id)!), 'list task hidden from views');
ok(!L.isHiddenTask(getDB().tasks.find(t => t.id === t3.id)!), 'locked task (own lock) still listed by title');
const P2 = project(getDB(), opts());
ok(JSON.stringify(P2.get(keyOf('task', t1.id))) === JSON.stringify(r1), 'locking again does not change the synced record (no re-upload)');

console.log('Unlock');
ok(await L.unlock('wrong password') === false, 'wrong password refused');
ok(await L.unlock('correct horse 42') === true, 'right password accepted');
await settle();
const back = getDB().tasks.find(t => t.id === t1.id)!;
ok(back.title === 'Surprise party for Asha' && back.notes === 'Guest list in the shoebox' && back.checklist[0]?.title === 'Book the hall' && back.tags[0] === 'family' && back.dueDate === '2026-12-31', 'all fields restored');
ok(getDB().tasks.find(t => t.id === t3.id)!.notes.includes('HDFC0001234'), 'locked task notes restored');
const P3 = project(getDB(), opts());
ok(JSON.stringify(P3.get(keyOf('task', t1.id))) === JSON.stringify(r1), 'unlocking does not change the synced record');

console.log('Another device receives the records');
const now = new Date().toISOString();
const rows = new Map<string, Row>([...P3].map(([k, r]) => [k, { ...r, payload: Object.fromEntries(Object.entries(r.payload).filter(([x]) => x !== '_replace')), deleted: false, client_ts: now, updated_at: now }]));
const kids = indexChildren(rows);
const remote = buildTask(rows.get(keyOf('task', t1.id))!, kids.get(keyOf('task', t1.id)) ?? [], {});
ok(remote.veiled && remote.title === '' && remote.sealScope === 'list', 'arrives encrypted');
ok(buildList(rows.get(keyOf('list', list.id))!).locked === true, 'list arrives locked');

console.log('Edit while unlocked → re-encrypted');
actions.updateTask(t1.id, { notes: 'Moved to the terrace' });
await settle(); await settle();
const P4 = project(getDB(), opts());
const r1b = P4.get(keyOf('task', t1.id))!;
ok(r1b.payload.sealed !== r1.payload.sealed && !JSON.stringify(r1b).includes('terrace'), 'new blob, still no plain text');

console.log('Remove a lock');
L.lockTask(t3.id, false);
await settle();
const P5 = project(getDB(), opts());
const r3b = P5.get(keyOf('task', t3.id))!;
ok(r3b.payload.sealed === null && String(r3b.payload.notes).includes('HDFC0001234') && P5.has(keyOf('checklist_item', 'c2')), 'unlocked task syncs plain again and clears the blob');
L.lockTask(t3.id, true);
await settle(); await settle();

console.log('Change password');
const before = String(project(getDB(), opts()).get(keyOf('task', t2.id))!.payload.sealed);
ok(await L.changePassword('nope', 'new pass 77', '') === false, 'wrong current password refused');
ok(await L.changePassword('correct horse 42', 'new pass 77', 'seventy') === true, 'changed');
await settle(); await settle();
const after = String(project(getDB(), opts()).get(keyOf('task', t2.id))!.payload.sealed);
ok(L.saltOf(after) !== L.saltOf(before) && L.saltOf(after) === L.saltOf(getDB().settings.lockCheck), 're-encrypted with the new password');
await L.lockNow();
ok(await L.unlock('correct horse 42') === false, 'old password no longer opens');
ok(await L.unlock('new pass 77') === true, 'new password opens');
await settle();
ok(getDB().tasks.find(t => t.id === t2.id)!.title === 'Ring for Meera', 'content intact after change');

console.log('Forgot password → reset');
await L.lockNow();
await L.resetPassword('fresh start 9', '');
await settle();
const veiled = getDB().tasks.filter(t => t.veiled);
ok(veiled.length === 3, 'items locked with the old password stay locked');
ok(await L.unlockOlder('wrong', veiled[0].sealed!) === false, 'wrong old password refused');
ok(await L.unlockOlder('new pass 77', veiled[0].sealed!) === true, 'old password opens them');
await settle(); await settle();
ok(getDB().tasks.every(t => !t.veiled), 'all open');
const migrated = String(project(getDB(), opts()).get(keyOf('task', t1.id))!.payload.sealed);
ok(L.saltOf(migrated) === L.saltOf(getDB().settings.lockCheck), 'and now protected by the new password');

console.log('Moving a task out of a locked list makes it ordinary');
actions.updateTask(t2.id, { listId: null });
await settle();
const r2 = project(getDB(), opts()).get(keyOf('task', t2.id))!;
ok(r2.payload.title === 'Ring for Meera' && r2.payload.sealed === null, 'plain again');

// Export test vector for the Apple apps' crypto (same password → must open there too).
const vec = { password: 'fresh start 9', blob: String(project(getDB(), opts()).get(keyOf('task', t1.id))!.payload.sealed), check: getDB().settings.lockCheck };
storage.set('vector', JSON.stringify(vec));
const fs = await import('node:fs');
fs.writeFileSync(new URL('./lock-vector.json', import.meta.url), JSON.stringify(vec, null, 2));

update(d => d);
console.log(fails ? `\n${fails} FAILED` : '\nAll lock tests passed');
process.exit(fails ? 1 : 0);
