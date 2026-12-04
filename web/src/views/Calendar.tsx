import { useMemo, useState } from 'react';
import { ChevronLeft, ChevronRight, Plus } from 'lucide-react';
import { actions, useDB } from '../lib/store';
import { WEEKDAY_SHORT, addDays, dkey, parseKey, startOfMonth, startOfWeek, today, todayKey } from '../lib/dates';
import { isDone, isScheduled } from '../lib/habits';
import { play } from '../lib/sound';
import { checkHabit } from '../lib/feedback';
import { Checkbox, PriorityFlag } from '../components/ui';

export function CalendarView({ onOpenTask }: { onOpenTask: (id: string) => void }) {
  const tasks = useDB(d => d.tasks);
  const habits = useDB(d => d.habits);
  const weekStartsOn = useDB(d => d.settings.weekStartsOn);
  const [month, setMonth] = useState(startOfMonth(today()));
  const [sel, setSel] = useState(todayKey());
  const [draft, setDraft] = useState('');

  const days = useMemo(() => {
    const start = startOfWeek(month, weekStartsOn);
    const all = Array.from({ length: 42 }, (_, i) => addDays(start, i));
    return all[35].getMonth() !== month.getMonth() ? all.slice(0, 35) : all;
  }, [month, weekStartsOn]);

  const byDay = useMemo(() => {
    const m = new Map<string, typeof tasks>();
    for (const t of tasks) {
      const k = t.dueDate ?? (t.completedAt ? dkey(new Date(t.completedAt)) : null);
      if (k) m.set(k, [...(m.get(k) ?? []), t]);
    }
    return m;
  }, [tasks]);

  const live = habits.filter(h => !h.archived);
  const tk = todayKey();
  const selTasks = (byDay.get(sel) ?? []).sort((a, b) => Number(!!a.completedAt) - Number(!!b.completedAt) || (a.dueTime ?? '99').localeCompare(b.dueTime ?? '99'));
  const selHabits = live.filter(h => isScheduled(h, parseKey(sel)) || isDone(h, sel));
  const title = month.toLocaleDateString(undefined, { month: 'long', year: 'numeric' });

  return (
    <div className="page wide">
      <div className="cal-head">
        <h1>{title}</h1>
        <div className="grow" />
        <div className="segmented">
          <button aria-label="Previous month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() - 1, 1))}><ChevronLeft size={15} /></button>
          <button className="on" onClick={() => { setMonth(startOfMonth(today())); setSel(tk); }}>Today</button>
          <button aria-label="Next month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() + 1, 1))}><ChevronRight size={15} /></button>
        </div>
      </div>

      <div className="month" role="grid" aria-label={title}>
        {Array.from({ length: 7 }, (_, i) => <div key={i} className="dow">{WEEKDAY_SHORT[(i + weekStartsOn) % 7]}</div>)}
        {days.map(d => {
          const k = dkey(d);
          const ts = byDay.get(k) ?? [];
          const habDone = live.filter(h => isDone(h, k));
          return (
            <div key={k} role="gridcell" aria-selected={sel === k}
              className={`cell ${d.getMonth() !== month.getMonth() ? 'other' : ''} ${k === tk ? 'today' : ''} ${sel === k ? 'sel' : ''}`}
              onClick={() => setSel(k)}>
              <div className="num">{d.getDate()}</div>
              {ts.slice(0, 3).map(t => (
                <div key={t.id} className={`ev ${t.completedAt ? 'done' : ''}`} style={{ ['--c' as string]: t.priority ? `var(--p${t.priority})` : 'var(--accent)' }}>{t.title}</div>
              ))}
              {ts.length > 3 && <div className="tiny muted" style={{ paddingLeft: 6 }}>+{ts.length - 3} more</div>}
              {(habDone.length > 0 || ts.length > 0) && (
                <div className="habdots">
                  {ts.length > 0 && <i className="only-sm" style={{ ['--c' as string]: 'var(--accent)' }} />}
                  {habDone.slice(0, 5).map(h => <i key={h.id} style={{ ['--c' as string]: h.color }} />)}
                </div>
              )}
            </div>
          );
        })}
      </div>

      <div className="grid2" style={{ marginTop: 18 }}>
        <div className="card">
          <h3>{parseKey(sel).toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })}</h3>
          <div className="quick-add" style={{ marginBottom: 8, background: 'var(--bg)' }}>
            <Plus size={16} color="var(--accent)" />
            <input value={draft} placeholder="Add a task on this day" onChange={e => setDraft(e.target.value)}
              onKeyDown={e => { if (e.key === 'Enter' && draft.trim()) { actions.addTask({ title: draft.trim(), dueDate: sel, when: 'anytime' }); play('drop'); setDraft(''); } }} />
          </div>
          {selTasks.length === 0 && <div className="muted tiny" style={{ padding: '8px 4px' }}>No tasks. A day with room to breathe.</div>}
          {selTasks.map(t => (
            <div key={t.id} className={`task-row ${t.completedAt ? 'done' : ''}`} onClick={() => onOpenTask(t.id)}>
              <Checkbox checked={!!t.completedAt} priority={t.priority} onChange={() => { play(t.completedAt ? 'uncheck' : 'check'); actions.toggleTask(t.id); }} />
              <span className="title">{t.title}</span>
              <span className="meta">{t.dueTime}{t.priority > 0 && <PriorityFlag p={t.priority} size={13} />}</span>
            </div>
          ))}
        </div>
        <div className="card">
          <h3>Habits</h3>
          {selHabits.length === 0 && <div className="muted tiny" style={{ padding: '8px 4px' }}>No habits scheduled.</div>}
          {selHabits.map(h => {
            const done = isDone(h, sel);
            const future = sel > tk;
            return (
              <div key={h.id} className={`task-row ${done ? 'done' : ''}`}>
                <Checkbox round checked={done} color={h.color} onChange={() => !future && checkHabit(h, sel, 'toggle')} label={`Check in ${h.name}`} />
                <span style={{ fontSize: 16 }}>{h.icon}</span>
                <span className="title">{h.name}</span>
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
}
