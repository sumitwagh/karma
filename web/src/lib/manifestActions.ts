import type { Manifestation, ManifestStatus } from './types';
import { actions, getDB } from './store';
import { progress } from './manifest';
import { celebrate } from './feedback';
import { play } from './sound';
import { dkey, uid } from './dates';

const get = (id: string) => getDB().manifestations.find(m => m.id === id);

/** Apply a change, then handle auto-completion and quarter-way celebrations. */
function change(id: string, fn: (m: Manifestation) => Manifestation, sound: 'check' | 'success' | 'uncheck' = 'check') {
  const before = get(id);
  if (!before) return;
  const p0 = progress(before);
  actions.patchManifest(id, m => {
    const next = fn(m);
    return next.status === 'notStarted' && progress(next) > 0 ? { ...next, status: 'inProgress' } : next;
  });
  const after = get(id)!;
  const p1 = progress(after);
  if (p1 >= 1 && after.status !== 'completed') {
    actions.patchManifest(id, m => ({ ...m, status: 'completed', completedAt: new Date().toISOString(), celebrated: 100 }));
    celebrate({ title: `Manifested: ${after.title}`, message: 'You did the work. Let it land.', emoji: '✨', big: true });
    return;
  }
  if (p1 < 1 && after.status === 'completed' && p1 < p0) actions.patchManifest(id, m => ({ ...m, status: 'inProgress', completedAt: null }));
  const crossed = [75, 50, 25].find(q => q / 100 <= p1 && q / 100 > p0 && q > after.celebrated);
  if (crossed) {
    actions.patchManifest(id, m => ({ ...m, celebrated: crossed }));
    celebrate({ title: `${crossed}% of the way`, message: `${after.title}. Keep taking the next step.`, emoji: '🌟', big: true, badge: `${crossed}%` });
    return;
  }
  play(sound);
}

export const manifestActions = {
  log(id: string, amount: number, note = '', date = new Date()) {
    change(id, m => ({ ...m, logs: [...m.logs, { id: uid(), date: date.toISOString(), amount, note }] }));
  },
  toggleDay(id: string, day = new Date()) {
    const k = dkey(day);
    const m = get(id);
    if (!m) return;
    const has = m.logs.some(l => dkey(new Date(l.date)) === k);
    if (has) change(id, x => ({ ...x, logs: x.logs.filter(l => dkey(new Date(l.date)) !== k) }), 'uncheck');
    else change(id, x => ({ ...x, logs: [...x.logs, { id: uid(), date: day.toISOString(), amount: 1, note: '' }] }));
  },
  toggleMilestone(id: string, msId: string) {
    const m = get(id);
    const ms = m?.milestones.find(x => x.id === msId);
    if (!m || !ms) return;
    change(id, x => ({ ...x, milestones: x.milestones.map(y => y.id === msId ? { ...y, done: !y.done, doneAt: y.done ? null : new Date().toISOString() } : y) }),
      ms.done ? 'uncheck' : 'success');
  },
  setStatus(id: string, status: ManifestStatus) {
    const m = get(id);
    actions.patchManifest(id, x => ({ ...x, status, completedAt: status === 'completed' ? new Date().toISOString() : null }));
    if (status === 'completed' && m) celebrate({ title: `Manifested: ${m.title}`, message: 'You did the work. Let it land.', emoji: '✨', big: true });
    else play('tap');
  },
};
