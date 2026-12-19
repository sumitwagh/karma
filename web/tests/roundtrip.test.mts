// Every entity survives web data → sync records → web data unchanged (hash-identical).
import './shim.mts';
const { getDB, actions } = await import('../src/lib/store.ts');
const C = await import('../src/cloud/canonical.ts');
type Row = import('../src/cloud/canonical.ts').Row;
type DB = import('../src/lib/types.ts').DB;

const db0 = getDB();
db0.tasks[3].tags = ['reading', 'Focus'];
actions.addImage({ id: 'img1', manifestationId: db0.manifestations[0].id, caption: 'Beach run', width: 1200, height: 1600, path: 'u/img1.jpg', createdAt: new Date().toISOString(), order: 1 });
actions.addImage({ id: 'img2', manifestationId: null, caption: '', width: 1600, height: 900, path: null, createdAt: new Date().toISOString(), order: 2 });
actions.patchBook(db0.books[0].id, { coverId: 'cov1', coverPath: 'u/cov1.jpg', notes: 'Chapter 4 is gold' });
const db: DB = getDB();
const opts = { tagIds: {} as Record<string, string>, tagNames: {} as Record<string, string>, includeManifest: true, newId: () => crypto.randomUUID() };
const P = C.project(db, opts);
const now = new Date().toISOString();
const mirror = new Map<string, Row>([...P].map(([k, r]) => [k, { ...r, deleted: false, client_ts: now, updated_at: now }]));
const kids = C.indexChildren(mirror);
const out: DB = { ...db, lists: [], tasks: [], habits: [], focus: [], countdowns: [], manifestations: [], images: [], books: [] };
for (const [k, r] of mirror) {
  const c = kids.get(k) ?? [];
  switch (r.entity) {
    case 'settings': out.settings = C.applySettings(out.settings, r.payload); break;
    case 'list': out.lists.push(C.buildList(r)); break;
    case 'task': out.tasks.push(C.buildTask(r, c, opts.tagNames)); break;
    case 'habit': out.habits.push(C.buildHabit(r, c)); break;
    case 'focus_session': out.focus.push(C.buildFocus(r)); break;
    case 'countdown': out.countdowns.push(C.buildCountdown(r)); break;
    case 'manifestation': out.manifestations.push(C.buildManifestation(r, c)); break;
    case 'manifest_image': out.images.push(C.buildImage(r)); break;
    case 'book': out.books.push(C.buildBook(r)); break;
  }
}
const P2 = C.project(out, opts);
let bad = 0;
for (const [k, r] of P) {
  const r2 = P2.get(k);
  if (!r2) { console.log('MISSING after rebuild', k); bad++; continue; }
  if (C.recHash(r) !== C.recHash(r2)) { console.log('HASH DIFF', k, JSON.stringify(r.payload), '\n   vs', JSON.stringify(r2.payload)); bad++; }
}
for (const k of P2.keys()) if (!P.has(k)) { console.log('EXTRA after rebuild', k); bad++; }
const counts: Record<string, number> = {};
for (const r of P.values()) counts[r.entity] = (counts[r.entity] ?? 0) + 1;
console.log('records by entity', counts);
console.log(bad ? `FAIL (${bad})` : `PASS: ${P.size} records round-trip identically`);
process.exit(bad ? 1 : 0);
