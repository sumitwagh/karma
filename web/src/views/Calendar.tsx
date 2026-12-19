import { useMemo, useState } from 'react';
import { Check, ChevronLeft, ChevronRight, ChevronDown, ChevronUp, Maximize2, Minimize2, Plus } from 'lucide-react';
import type { Habit, Task } from '../lib/types';
import { actions, useDB } from '../lib/store';
import { WEEKDAY_SHORT, WEEKDAY_LETTER, addDays, dkey, parseKey, startOfMonth, startOfWeek, today, todayKey } from '../lib/dates';
import { activeOn, amount, dailyTarget, isDone, isScheduled } from '../lib/habits';
import { play } from '../lib/sound';
import { checkHabit } from '../lib/feedback';
import { Checkbox, PriorityFlag, Segmented } from '../components/ui';
import { useSwipe } from '../components/useSwipe';
import { useVisibleTasks } from './Locks';

type Mode = 'day' | 'week' | 'month';

export function CalendarView({ onOpenTask }: { onOpenTask: (id: string) => void }) {
  const tasks = useVisibleTasks();
  const habits = useDB(d => d.habits);
  const weekStartsOn = useDB(d => d.settings.weekStartsOn);
  const [mode, setModeState] = useState<Mode>(() => (localStorage.getItem('karma.cal.mode') as Mode) || 'month');
  const [folded, setFolded] = useState(() => localStorage.getItem('karma.cal.folded') === '1');
  const [full, setFull] = useState(() => localStorage.getItem('karma.cal.full') === '1');
  const [sel, setSel] = useState(todayKey());
  const [page, setPage] = useState(() => startOfMonth(today()));
  const [dir, setDir] = useState(1);
  const tk = todayKey();
  const selDate = parseKey(sel);

  const setMode = (m: Mode) => { setModeState(m); localStorage.setItem('karma.cal.mode', m); setPage(m === 'month' ? startOfMonth(selDate) : startOfWeek(selDate, weekStartsOn)); };
  const toggleFold = () => { setFolded(f => { localStorage.setItem('karma.cal.folded', f ? '0' : '1'); return !f; }); play('tap'); };
  const toggleFull = () => { setFull(f => { localStorage.setItem('karma.cal.full', f ? '0' : '1'); return !f; }); play('tap'); };

  const byDay = useMemo(() => {
    const m = new Map<string, Task[]>();
    for (const t of tasks) {
      const k = t.dueDate ?? (t.completedAt ? dkey(new Date(t.completedAt)) : null);
      if (k) m.set(k, [...(m.get(k) ?? []), t]);
    }
    return m;
  }, [tasks]);
  const live = habits.filter(h => !h.archived);
  const habitsOn = (k: string) => live.filter(h => isScheduled(h, parseKey(k)) || isDone(h, k));

  const monthPage = mode === 'month' ? startOfMonth(page) : page;
  const days = useMemo(() => {
    if (mode !== 'month') return Array.from({ length: 7 }, (_, i) => addDays(startOfWeek(page, weekStartsOn), i));
    if (folded && !full) return Array.from({ length: 7 }, (_, i) => addDays(startOfWeek(selDate, weekStartsOn), i));
    const start = startOfWeek(monthPage, weekStartsOn);
    const all = Array.from({ length: 42 }, (_, i) => addDays(start, i));
    return all[35].getMonth() !== monthPage.getMonth() ? all.slice(0, 35) : all;
  }, [mode, page, folded, full, sel, weekStartsOn]); // eslint-disable-line react-hooks/exhaustive-deps

  const move = (step: number) => {
    setDir(step);
    if (mode === 'month') {
      const next = new Date(monthPage.getFullYear(), monthPage.getMonth() + step, 1);
      setPage(next);
      setSel(dkey(next.getMonth() === today().getMonth() && next.getFullYear() === today().getFullYear() ? today() : next));
    } else if (mode === 'week') {
      setPage(addDays(startOfWeek(page, weekStartsOn), step * 7));
      setSel(dkey(addDays(selDate, step * 7)));
    } else {
      const d = addDays(selDate, step);
      setSel(dkey(d)); setPage(startOfWeek(d, weekStartsOn));
    }
  };
  const select = (k: string) => {
    setDir(k > sel ? 1 : -1);
    setSel(k);
    const d = parseKey(k);
    if (mode === 'month' && d.getMonth() !== monthPage.getMonth()) setPage(startOfMonth(d));
    play('tap');
  };
  const goToday = () => { setSel(tk); setPage(mode === 'month' ? startOfMonth(today()) : startOfWeek(today(), weekStartsOn)); };
  const swipe = useSwipe({ onLeft: () => move(1), onRight: () => move(-1), threshold: 50 });

  const habitState = (k: string) => {
    const d = parseKey(k);
    if (k > tk) return null;
    const act = activeOn(live, d);
    if (!act.length) return null;
    const done = act.filter(h => isDone(h, k)).length;
    return done === act.length ? 1 : done / act.length;
  };

  const title = (mode === 'month' ? monthPage : selDate).toLocaleDateString(undefined, { month: 'long', year: 'numeric' });

  const header = (
    <div className="cal-head">
      <h1>{title}</h1>
      <div className="grow" />
      <Segmented value={mode} onChange={setMode} options={[{ value: 'day', label: 'Day' }, { value: 'week', label: 'Week' }, { value: 'month', label: 'Month' }]} />
      <div className="segmented">
        <button aria-label="Previous" onClick={() => move(-1)}><ChevronLeft size={15} /></button>
        <button className="on" onClick={goToday}>Today</button>
        <button aria-label="Next" onClick={() => move(1)}><ChevronRight size={15} /></button>
      </div>
      {mode === 'month' && (
        <button className="icon-btn hide-sm" style={{ background: 'var(--fill)' }} title={full ? 'Compact calendar with day list' : 'Full month'}
          aria-label={full ? 'Collapse to compact calendar' : 'Expand to full month'} onClick={toggleFull}>
          {full ? <Minimize2 size={15} /> : <Maximize2 size={15} />}
        </button>
      )}
    </div>
  );

  // ——— Full month (expanded) ———
  if (full && mode === 'month') {
    return (
      <div className="page wide">
        {header}
        <div className="month" role="grid" aria-label={title} {...swipe.handlers}>
          {Array.from({ length: 7 }, (_, i) => <div key={i} className="dow">{WEEKDAY_SHORT[(i + weekStartsOn) % 7]}</div>)}
          {days.map(d => {
            const k = dkey(d);
            const ts = byDay.get(k) ?? [];
            const hs = k <= tk ? habitsOn(k) : [];
            return (
              <div key={k} role="gridcell" aria-selected={sel === k}
                className={`cell ${d.getMonth() !== monthPage.getMonth() ? 'other' : ''} ${k === tk ? 'today' : ''} ${sel === k ? 'sel' : ''}`}
                onClick={() => select(k)}>
                <div className="num">{d.getDate()}</div>
                {ts.slice(0, 3).map(t => (
                  <div key={t.id} className={`ev ${t.completedAt ? 'done' : ''}`} style={{ ['--c' as string]: t.priority ? `var(--p${t.priority})` : 'var(--accent)' }}
                    onClick={e => { e.stopPropagation(); onOpenTask(t.id); }}>{t.title}</div>
                ))}
                {ts.length > 3 && <div className="tiny muted" style={{ paddingLeft: 6 }}>+{ts.length - 3} more</div>}
                {hs.length > 0 && (
                  <div className="habit-dots">
                    {hs.map(h => {
                      const done = isDone(h, k);
                      return (
                        <button key={h.id} className={`hd ${done ? 'on' : ''}`} style={{ ['--c' as string]: h.color }} title={`${h.name}${done ? ' ✓' : ''}`}
                          aria-label={`${done ? 'Undo' : 'Check in'} ${h.name} on ${d.toDateString()}`}
                          onClick={e => { e.stopPropagation(); checkHabit(h, k, 'toggle'); }}>
                          {done ? <Check size={9} strokeWidth={4} /> : h.icon}
                        </button>
                      );
                    })}
                  </div>
                )}
              </div>
            );
          })}
        </div>
        <div className="tiny muted" style={{ marginTop: 10 }}>Tap a habit icon in any past day to check it in. Tap a task to open it.</div>
      </div>
    );
  }

  // ——— Compact calendar + agenda ———
  return (
    <div className="page wide cal-compact">
      {header}
      <div className="cal-split">
        <div className="cal-panel">
          <div className="mini-grid" role="grid" aria-label={title} {...swipe.handlers}
            style={{ transform: swipe.dx ? `translateX(${swipe.dx * 0.3}px)` : undefined }}>
            {Array.from({ length: 7 }, (_, i) => <span key={i} className="dow">{WEEKDAY_LETTER[(i + weekStartsOn) % 7]}</span>)}
            {days.map((d, i) => {
              const k = dkey(d);
              const ts = byDay.get(k) ?? [];
              const hs = habitState(k);
              const other = mode === 'month' && !folded && d.getMonth() !== monthPage.getMonth();
              return (
                <button key={k} role="gridcell" aria-selected={sel === k} className={`mini-day ${sel === k ? 'sel' : ''} ${k === tk ? 'today' : ''} ${other ? 'other' : ''} ${mode !== 'month' ? 'tall' : ''}`}
                  style={{ animationDelay: `${Math.min(i, 14) * 8}ms`, ['--dir' as string]: dir }} aria-label={`${d.toDateString()}${ts.length ? `, ${ts.length} tasks` : ''}${hs === 1 ? ', all habits done' : ''}`}
                  onClick={() => select(k)}>
                  <span className="n">{d.getDate()}</span>
                  <span className="marks">
                    {ts.slice(0, 3).map(t => <i key={t.id} className="tdot" style={{ background: t.completedAt ? 'var(--ink3)' : t.priority ? `var(--p${t.priority})` : 'var(--accent)' }} />)}
                    {hs === 1 && <i className="hcheck" aria-hidden><Check size={8} strokeWidth={4} /></i>}
                    {hs !== null && hs < 1 && hs > 0 && <i className="hring" style={{ ['--p' as string]: `${hs * 360}deg` }} aria-hidden />}
                  </span>
                </button>
              );
            })}
          </div>
          {mode === 'month' && (
            <button className="fold-handle" onClick={toggleFold} aria-label={folded ? 'Show whole month' : 'Fold to this week'} title={folded ? 'Show whole month' : 'Fold to this week'}>
              <span className="grab" />{folded ? <ChevronDown size={14} /> : <ChevronUp size={14} />}
            </button>
          )}
          <HabitStrip habits={habitsOn(sel)} day={sel} />
        </div>
        <Agenda day={sel} key={sel} dir={dir} tasks={byDay.get(sel) ?? []} habits={habitsOn(sel)} onOpenTask={onOpenTask} />
      </div>
    </div>
  );
}

/** The selected day's habits as big tappable circles right under the grid. */
function HabitStrip({ habits, day }: { habits: Habit[]; day: string }) {
  const future = day > todayKey();
  if (!habits.length) return null;
  return (
    <div className="habit-strip" role="group" aria-label="Habits for this day">
      {habits.map(h => {
        const done = isDone(h, day);
        const part = h.goalType === 'amount' && !done ? amount(h, day) / dailyTarget(h) : 0;
        return (
          <button key={h.id} className={`hs ${done ? 'on' : ''}`} disabled={future} style={{ ['--c' as string]: h.color, ['--p' as string]: `${part * 360}deg` }}
            aria-label={`${done ? 'Undo' : 'Check in'} ${h.name}`} onClick={() => checkHabit(h, day, 'toggle')}>
            <span className={`hs-circle ${part > 0 ? 'part' : ''}`}>{done ? <Check size={16} strokeWidth={3.5} /> : <span>{h.icon}</span>}</span>
            <span className="hs-name">{h.name}</span>
          </button>
        );
      })}
    </div>
  );
}

function Agenda({ day, tasks, habits, onOpenTask, dir }: { day: string; tasks: Task[]; habits: Habit[]; onOpenTask: (id: string) => void; dir: number }) {
  const [draft, setDraft] = useState('');
  const tk = todayKey();
  const d = parseKey(day);
  const n = Math.round((d.getTime() - today().getTime()) / 86_400_000);
  const rel = n === 0 ? 'Today' : n === 1 ? 'Tomorrow' : n === -1 ? 'Yesterday' : n < 0 ? `${-n} days ago` : `In ${n} days`;
  const sorted = [...tasks].sort((a, b) => Number(!!a.completedAt) - Number(!!b.completedAt) || (a.dueTime ?? '99').localeCompare(b.dueTime ?? '99'));
  const doneCount = tasks.filter(t => t.completedAt).length;
  const habDone = habits.filter(h => isDone(h, day)).length;
  return (
    <div className="agenda" style={{ ['--dir' as string]: dir }}>
      <div className="agenda-head">
        <div>
          <div className="agenda-title">{d.toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })}</div>
          <div className="tiny muted">{rel}</div>
        </div>
      </div>
      <div className="quick-add" style={{ marginBottom: 10 }}>
        <Plus size={16} color="var(--accent)" />
        <input value={draft} placeholder="Add a task on this day" aria-label="New task on this day" onChange={e => setDraft(e.target.value)}
          onKeyDown={e => { if (e.key === 'Enter' && draft.trim()) { actions.addTask({ title: draft.trim(), dueDate: day, when: 'anytime' }); play('drop'); setDraft(''); } }} />
      </div>
      <div className="group-head">Tasks {tasks.length > 0 && <span className="n">{doneCount}/{tasks.length}</span>}</div>
      {sorted.length === 0 && <div className="muted tiny" style={{ padding: '6px 8px 10px' }}>{day > tk ? 'Nothing planned yet.' : 'No tasks on this day.'}</div>}
      {sorted.map(t => (
        <div key={t.id} className={`task-row ${t.completedAt ? 'done' : ''}`} onClick={() => onOpenTask(t.id)}>
          <Checkbox checked={!!t.completedAt} priority={t.priority} onChange={() => { play(t.completedAt ? 'uncheck' : 'check'); actions.toggleTask(t.id); }} />
          <span className="title">{t.title}</span>
          <span className="meta">{t.dueTime}{t.priority > 0 && <PriorityFlag p={t.priority} size={13} />}</span>
        </div>
      ))}
      {habits.length > 0 && (
        <>
          <div className="group-head" style={{ marginTop: 8 }}>Habits <span className="n">{habDone}/{habits.length}</span></div>
          {habits.map(h => {
            const done = isDone(h, day);
            return (
              <div key={h.id} className={`task-row ${done ? 'done' : ''}`}>
                <Checkbox round checked={done} color={h.color} onChange={() => day <= tk && checkHabit(h, day, 'toggle')} label={`Check in ${h.name}`} />
                <span style={{ fontSize: 16 }}>{h.icon}</span>
                <span className="title">{h.name}</span>
                {h.goalType === 'amount' && <span className="meta">{amount(h, day)}/{dailyTarget(h)} {h.unit}</span>}
              </div>
            );
          })}
          {day > tk && <div className="tiny muted" style={{ padding: '4px 8px' }}>You can check in once the day arrives.</div>}
        </>
      )}
    </div>
  );
}
