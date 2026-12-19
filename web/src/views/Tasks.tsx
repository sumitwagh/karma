import { useMemo, useRef, useState } from 'react';
import { ArrowUpDown, Calendar, CalendarClock, ChevronRight, Inbox, Layers, Archive, BookCheck, Plus, Star, Trash2, X, ListChecks, Sun, Lock, LockOpen } from 'lucide-react';
import type { Priority, Task } from '../lib/types';
import { actions, useDB } from '../lib/store';
import { parseQuickAdd } from '../lib/quickadd';
import { addDays, diffDays, dkey, parseKey, relativeLabel, today, todayKey } from '../lib/dates';
import { play } from '../lib/sound';
import { toast, checkHabit } from '../lib/feedback';
import { ManifestMiniWidgets } from '../components/ManifestWidgets';
import { activeOn, isDone, dailyTarget, amount } from '../lib/habits';
import { Checkbox, Empty, PriorityButton, PriorityFlag } from '../components/ui';
import { DeadlinePicker } from '../components/DeadlinePicker';
import { useSwipe } from '../components/useSwipe';
import { useLockbox } from '../lib/lockbox';
import { LockNowButton, LockedListScreen, LockedTaskContent, UnlockPrompt, requireUnlock, toggleListLock, toggleTaskLock, useVisibleTasks } from './Locks';

export type SmartList = 'inbox' | 'today' | 'upcoming' | 'anytime' | 'someday' | 'logbook';
export type ListSel = { kind: 'smart'; id: SmartList } | { kind: 'list'; id: string };

export const SMART: { id: SmartList; name: string; icon: typeof Inbox; color: string }[] = [
  { id: 'inbox', name: 'Inbox', icon: Inbox, color: '#2F7FA6' },
  { id: 'today', name: 'Today', icon: Star, color: '#C9912A' },
  { id: 'upcoming', name: 'Upcoming', icon: CalendarClock, color: '#C2412D' },
  { id: 'anytime', name: 'Anytime', icon: Layers, color: '#2F7FA6' },
  { id: 'someday', name: 'Someday', icon: Archive, color: '#8C7B62' },
  { id: 'logbook', name: 'Logbook', icon: BookCheck, color: '#2F8F5B' },
];

export function filterTasks(tasks: Task[], sel: ListSel): Task[] {
  const tk = todayKey();
  if (sel.kind === 'list') return tasks.filter(t => t.listId === sel.id && !t.completedAt);
  switch (sel.id) {
    case 'inbox': return tasks.filter(t => !t.completedAt && t.when === 'inbox' && !t.dueDate && !t.listId);
    case 'today': return tasks.filter(t => !t.completedAt && t.dueDate !== null && t.dueDate <= tk);
    case 'upcoming': return tasks.filter(t => !t.completedAt && t.dueDate !== null && t.dueDate > tk);
    case 'anytime': return tasks.filter(t => !t.completedAt && t.when !== 'someday');
    case 'someday': return tasks.filter(t => !t.completedAt && t.when === 'someday');
    case 'logbook': return tasks.filter(t => t.completedAt);
  }
}

/** Recently finished tasks that belong to a view: today's for Today, last 7 days elsewhere. */
export function recentlyCompleted(tasks: Task[], sel: ListSel): Task[] {
  const startToday = today().getTime();
  const weekAgo = addDays(today(), -7).getTime();
  const tk = todayKey();
  const done = tasks.filter(t => t.completedAt && new Date(t.completedAt).getTime() >= weekAgo);
  let m: Task[];
  if (sel.kind === 'list') m = done.filter(t => t.listId === sel.id);
  else switch (sel.id) {
    case 'today': m = done.filter(t => new Date(t.completedAt!).getTime() >= startToday); break;
    case 'inbox': m = done.filter(t => t.when === 'inbox' && !t.listId); break;
    case 'upcoming': m = done.filter(t => t.dueDate !== null && t.dueDate > tk); break;
    case 'anytime': m = done.filter(t => t.when !== 'someday'); break;
    case 'someday': m = done.filter(t => t.when === 'someday'); break;
    default: m = [];
  }
  return m.sort((a, b) => b.completedAt!.localeCompare(a.completedAt!));
}

export function listCount(tasks: Task[], sel: ListSel) {
  if (sel.kind === 'smart' && sel.id === 'logbook') return 0;
  return filterTasks(tasks, sel).length;
}

type Group = { key: string; title: string; tasks: Task[]; tone?: 'danger' };

export function TasksView({ sel, selectedId, onSelect }: { sel: ListSel; selectedId: string | null; onSelect: (id: string | null) => void }) {
  const tasks = useVisibleTasks();
  const lists = useDB(d => d.lists);
  const hasLockPassword = useDB(d => !!d.settings.lockCheck);
  const lb = useLockbox();
  const list = sel.kind === 'list' ? lists.find(l => l.id === sel.id) : undefined;
  const listLocked = !!list?.locked && !lb.unlocked && hasLockPassword;
  const habits = useDB(d => d.habits);
  const sort = useDB(d => d.settings.taskSort);
  const [recent, setRecent] = useState<Set<string>>(new Set());

  const title = sel.kind === 'smart' ? SMART.find(s => s.id === sel.id)!.name : lists.find(l => l.id === sel.id)?.name ?? 'List';
  const smart = sel.kind === 'smart' ? SMART.find(s => s.id === sel.id)! : null;

  const groups = useMemo<Group[]>(() => {
    // Keep just-completed tasks visible for a moment so the check animation can finish.
    const base = filterTasks(tasks, sel);
    const extra = sel.kind === 'smart' && sel.id === 'logbook' ? [] : tasks.filter(t => recent.has(t.id) && !base.includes(t));
    const list = [...base, ...extra];
    const cmp = (a: Task, b: Task) => {
      if (sort === 'priority') return b.priority - a.priority || (a.dueDate ?? '9').localeCompare(b.dueDate ?? '9');
      if (sort === 'title') return a.title.localeCompare(b.title);
      return (a.dueDate ?? '9999').localeCompare(b.dueDate ?? '9999') || (a.dueTime ?? '99').localeCompare(b.dueTime ?? '99') || b.priority - a.priority || a.order - b.order;
    };
    list.sort(cmp);
    const tk = todayKey();
    if (sel.kind === 'smart' && sel.id === 'today') {
      const overdue = list.filter(t => t.dueDate! < tk && !recent.has(t.id));
      const rest = list.filter(t => !overdue.includes(t));
      return [overdue.length ? { key: 'overdue', title: 'Overdue', tasks: overdue, tone: 'danger' as const } : null, { key: 'today', title: 'Today', tasks: rest }].filter(Boolean) as Group[];
    }
    if (sel.kind === 'smart' && sel.id === 'upcoming') {
      const by = new Map<string, Task[]>();
      for (const t of list) by.set(t.dueDate!, [...(by.get(t.dueDate!) ?? []), t]);
      return [...by.entries()].map(([k, ts]) => ({ key: k, title: relativeLabel(k), tasks: ts }));
    }
    if (sel.kind === 'smart' && sel.id === 'logbook') {
      const by = new Map<string, Task[]>();
      for (const t of [...list].sort((a, b) => b.completedAt!.localeCompare(a.completedAt!))) {
        const k = dkey(new Date(t.completedAt!));
        by.set(k, [...(by.get(k) ?? []), t]);
      }
      return [...by.entries()].map(([k, ts]) => ({ key: k, title: relativeLabel(k).replace(' days overdue', ' days ago'), tasks: ts }));
    }
    if (sort === 'priority') {
      return ([3, 2, 1, 0] as Priority[]).map(p => ({ key: 'p' + p, title: ['No priority', 'Low', 'Medium', 'High'][p], tasks: list.filter(t => t.priority === p) })).filter(g => g.tasks.length);
    }
    return [{ key: 'all', title: '', tasks: list }];
  }, [tasks, sel, sort, recent]);

  const todaysHabits = sel.kind === 'smart' && sel.id === 'today' ? activeOn(habits, today()) : [];

  const toggle = (t: Task) => {
    const wasDone = !!t.completedAt;
    actions.toggleTask(t.id);
    if (!wasDone) {
      play('check');
      setRecent(r => new Set(r).add(t.id));
      setTimeout(() => setRecent(r => { const n = new Set(r); n.delete(t.id); return n; }), 1400);
      toast(`Completed “${t.title}”`, () => actions.updateTask(t.id, { completedAt: null }));
    } else play('uncheck');
  };

  const empty = groups.every(g => g.tasks.length === 0) && todaysHabits.length === 0;
  const nextSort = () => actions.setSettings({ taskSort: sort === 'date' ? 'priority' : sort === 'priority' ? 'title' : 'date' });

  return (
    <div className="page">
      <div className="page-head">
        {smart && <smart.icon size={24} color={smart.color} style={{ flex: 'none' }} />}
        <h1>{title}</h1>
        <div className="grow" />
        <button className="btn ghost sm" onClick={nextSort} title="Change sort" aria-label={`Sort by ${sort}`}>
          <ArrowUpDown size={14} /> {sort === 'date' ? 'Date' : sort === 'priority' ? 'Priority' : 'Title'}
        </button>
        {list?.locked && <LockNowButton />}
        {list && (
          <button className={`icon-btn ${list.locked ? 'on' : ''}`} title={list.locked ? 'Remove lock' : 'Lock list'} aria-label={list.locked ? 'Remove lock from list' : 'Lock list'}
            onClick={() => toggleListLock(list.id, !!list.locked, list.name)}>
            {list.locked ? <Lock size={16} /> : <LockOpen size={16} />}
          </button>
        )}
        {sel.kind === 'list' && (
          <button className="icon-btn" title="Delete list" aria-label="Delete list" onClick={() => {
            const del = () => { if (confirm(`Delete “${title}”? Its tasks move to Anytime${list?.locked ? ' and are no longer locked' : ''}.`)) actions.deleteList(sel.id); };
            if (list?.locked) requireUnlock(del); else del();
          }}>
            <Trash2 size={16} />
          </button>
        )}
      </div>

      {listLocked && list ? <LockedListScreen name={list.name} /> : <>

      {sel.kind === 'smart' && sel.id === 'today' && <ManifestMiniWidgets />}
      {!(sel.kind === 'smart' && sel.id === 'logbook') && <QuickAdd sel={sel} />}

      {todaysHabits.length > 0 && (
        <>
          <div className="group-head"><Sun size={13} /> Habits <span className="n">{todaysHabits.filter(h => isDone(h, todayKey())).length}/{todaysHabits.length}</span></div>
          {todaysHabits.map(h => {
            const done = isDone(h, todayKey());
            return (
              <div key={h.id} className={`task-row ${done ? 'done' : ''}`} onClick={() => checkHabit(h, todayKey(), 'increment')}>
                <Checkbox round checked={done} color={h.color} onChange={() => checkHabit(h, todayKey(), 'increment')} label={`Check in ${h.name}`} />
                <span style={{ fontSize: 16 }}>{h.icon}</span>
                <span className="title">{h.name}</span>
                <span className="meta">{h.goalType === 'amount' ? `${amount(h, todayKey())}/${dailyTarget(h)} ${h.unit}` : 'Habit'}</span>
              </div>
            );
          })}
        </>
      )}

      {empty ? (
        <Empty icon={smart ? <smart.icon size={30} /> : <ListChecks size={30} />} color={smart?.color}
          title={sel.kind === 'smart' && sel.id === 'logbook' ? 'Nothing completed yet' : 'All clear'}
          text={sel.kind === 'smart' && sel.id === 'logbook' ? 'Finished tasks rest here.' : 'Nothing here. Enjoy the quiet, or add something above.'} />
      ) : groups.map(g => g.tasks.length > 0 && (
        <section key={g.key}>
          {g.title && (
            <div className="group-head" style={g.tone === 'danger' ? { color: 'var(--danger)' } : undefined}>
              {g.title} <span className="n">{g.tasks.length}</span>
              {g.key === 'overdue' && (
                <button className="btn ghost sm" style={{ marginLeft: 'auto', color: 'var(--accent)' }}
                  onClick={() => { g.tasks.forEach(t => actions.updateTask(t.id, { dueDate: todayKey() })); play('drop'); }}>Move to today</button>
              )}
            </div>
          )}
          {g.tasks.map(t => <TaskRow key={t.id} task={t} selected={selectedId === t.id} onSelect={() => onSelect(t.id)} onToggle={() => toggle(t)} />)}
        </section>
      ))}
      <RecentlyCompleted sel={sel} hidden={recent} selectedId={selectedId} onSelect={onSelect} onToggle={toggle} />
      </>}
    </div>
  );
}

function RecentlyCompleted({ sel, hidden, selectedId, onSelect, onToggle }: { sel: ListSel; hidden: Set<string>; selectedId: string | null; onSelect: (id: string) => void; onToggle: (t: Task) => void }) {
  const tasks = useVisibleTasks();
  const [open, setOpen] = useState(() => localStorage.getItem('karma.recentOpen') === '1');
  const items = recentlyCompleted(tasks, sel).filter(t => !hidden.has(t.id));
  if (!items.length) return null;
  const toggleOpen = () => { setOpen(o => { localStorage.setItem('karma.recentOpen', o ? '0' : '1'); return !o; }); play('tap'); };
  return (
    <section className="recent-done">
      <button className="group-head fold" aria-expanded={open} onClick={toggleOpen}>
        <ChevronRight size={13} className={`chev ${open ? 'open' : ''}`} />
        {sel.kind === 'smart' && sel.id === 'today' ? 'Completed today' : 'Recently completed'} <span className="n">{items.length}</span>
      </button>
      {open && (
        <div className="fold-body">
          {items.slice(0, 30).map(t => <TaskRow key={t.id} task={t} selected={selectedId === t.id} onSelect={() => onSelect(t.id)} onToggle={() => onToggle(t)} />)}
          <a className="tiny" href="#/tasks/logbook" style={{ color: 'var(--accent)', padding: '6px 8px', display: 'inline-block' }}>All completed tasks in Logbook →</a>
        </div>
      )}
    </section>
  );
}

function TaskRow({ task: t, selected, onSelect, onToggle }: { task: Task; selected: boolean; onSelect: () => void; onToggle: () => void }) {
  const lists = useDB(d => d.lists);
  const list = lists.find(l => l.id === t.listId);
  const due = t.dueDate ? diffDays(parseKey(t.dueDate), today()) : null;
  const doneItems = t.checklist.filter(c => c.done).length;
  const hasMeta = !!t.dueDate || !!list || t.checklist.length > 0 || t.tags.length > 0 || !!t.locked;
  const swipe = useSwipe({
    onRight: onToggle,
    onLeft: () => { actions.deleteTask(t.id); play('uncheck'); toast(`Deleted “${t.title}”`, () => actions.addTask(t)); },
  });
  return (
    <div className={`swipe-wrap ${swipe.dragging ? 'dragging' : ''}`}>
      <div className={`swipe-bg right ${swipe.dx > 0 ? 'show' : ''} ${swipe.armed && swipe.dx > 0 ? 'armed' : ''}`} aria-hidden>
        <ListChecks size={18} /> {t.completedAt ? 'Undo' : 'Complete'}
      </div>
      <div className={`swipe-bg left ${swipe.dx < 0 ? 'show' : ''} ${swipe.armed && swipe.dx < 0 ? 'armed' : ''}`} aria-hidden>
        Delete <Trash2 size={18} />
      </div>
    <div className={`task-row two ${t.completedAt ? 'done' : ''} ${selected ? 'selected' : ''}`} onClick={onSelect} role="button" tabIndex={0}
      style={{ transform: swipe.dx ? `translateX(${swipe.dx}px)` : undefined }} {...swipe.handlers}
      onKeyDown={e => { if (e.key === 'Enter') onSelect(); if (e.key === ' ') { e.preventDefault(); onToggle(); } if (e.key === 'Backspace' || e.key === 'Delete') { actions.deleteTask(t.id); toast(`Deleted “${t.title}”`, () => actions.addTask(t)); } }}>
      <Checkbox checked={!!t.completedAt} onChange={onToggle} priority={t.priority} label={`Complete ${t.title}`} />
      <div className="body">
        <span className="title">{t.title || 'Untitled'}</span>
        {t.notes && !t.completedAt && !t.locked && <span className="notes">{t.notes}</span>}
        {hasMeta && (
          <span className="meta-line">
            {t.dueDate && (
              <span className={t.completedAt ? '' : due! < 0 ? 'overdue' : due === 0 ? 'today' : 'future'}>
                <Calendar size={11} /> {relativeLabel(t.dueDate).replace(' days overdue', 'd overdue')}{t.dueTime ? ` · ${t.dueTime}` : ''}
              </span>
            )}
            {t.locked && <span className="lk-meta" title={t.veiled ? 'Locked' : 'Locked · open on this device'}>{t.veiled ? <Lock size={11} /> : <LockOpen size={11} />} Locked</span>}
            {list && <span><i className="dot" style={{ background: list.color }} />{list.locked && <Lock size={10} />}{list.name}</span>}
            {t.checklist.length > 0 && <span><ListChecks size={11} /> {doneItems}/{t.checklist.length}</span>}
            {t.tags.slice(0, 2).map(tag => <span key={tag}>#{tag}</span>)}
          </span>
        )}
      </div>
      {t.priority > 0 && !t.completedAt && <span className="flag-slot"><PriorityFlag p={t.priority} size={13} /></span>}
    </div>
    </div>
  );
}

function QuickAdd({ sel }: { sel: ListSel }) {
  const [text, setText] = useState('');
  const [prio, setPrio] = useState<Priority>(0);
  const [picked, setPicked] = useState<{ date: string | null; time: string | null } | null>(null);
  const ref = useRef<HTMLInputElement>(null);
  const parsed = text ? parseQuickAdd(text) : null;
  const due = picked ? picked.date : parsed?.dueDate ?? null;
  const dueTime = picked ? picked.time : parsed?.dueTime ?? null;
  const submit = () => {
    if (!parsed?.title) return;
    const base: Partial<Task> = { title: parsed.title, priority: parsed.priority ?? prio, tags: parsed.tags, dueDate: due, dueTime: due ? dueTime : null };
    if (sel.kind === 'list') { base.listId = sel.id; base.when = 'anytime'; }
    else if (sel.id === 'today' && !base.dueDate) { base.dueDate = todayKey(); base.when = 'anytime'; }
    else if (sel.id === 'upcoming' && !base.dueDate) { base.dueDate = dkey(addDays(today(), 1)); base.when = 'anytime'; }
    else if (sel.id === 'someday') base.when = 'someday';
    else if (sel.id === 'anytime') base.when = 'anytime';
    else base.when = base.dueDate ? 'anytime' : 'inbox';
    actions.addTask(base);
    play('drop');
    setText(''); setPrio(0); setPicked(null);
  };
  return (
    <div className="quick-add">
      <Plus size={18} color="var(--accent)" />
      <input ref={ref} value={text} onChange={e => setText(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') submit(); if (e.key === 'Escape') setText(''); }}
        placeholder={`Add a task… try “call mom tomorrow 6pm !high”`} aria-label="New task" />
      <DeadlinePicker compact date={due} time={dueTime} onChange={(d, t) => setPicked({ date: d, time: t })} />
      <PriorityButton value={parsed?.priority ?? prio} onChange={setPrio} />
    </div>
  );
}

export function TaskDetail({ id, onClose }: { id: string; onClose: () => void }) {
  const task = useDB(d => d.tasks.find(t => t.id === id));
  const lists = useDB(d => d.lists);
  const [newItem, setNewItem] = useState('');
  if (!task) return null;
  const set = (p: Partial<Task>) => actions.updateTask(task.id, p);
  const inLockedList = !!lists.find(l => l.id === task.listId)?.locked;
  if (task.veiled && task.sealScope === 'list') {
    // Its list was locked while this was open.
    return (
      <aside className="detail-pane" aria-label="Task details">
        <div className="detail-top"><div className="grow" /><button className="icon-btn" aria-label="Close" onClick={onClose}><X size={18} /></button></div>
        <div className="detail-body"><UnlockPrompt compact title="This task is in a locked list" text="Enter your password to see it." /></div>
      </aside>
    );
  }
  const moveTo = (listId: string | null) => {
    const go = () => set({ listId, when: listId ? 'anytime' : task.when });
    if (listId && lists.find(l => l.id === listId)?.locked) requireUnlock(go); else go();
  };
  return (
    <aside className="detail-pane" aria-label="Task details">
      <div className="detail-top">
        <Checkbox checked={!!task.completedAt} priority={task.priority} onChange={() => { play(task.completedAt ? 'uncheck' : 'check'); actions.toggleTask(task.id); }} />
        <DeadlinePicker date={task.dueDate} time={task.dueTime} onChange={(d, t) => set({ dueDate: d, dueTime: d ? t : null, when: d ? 'anytime' : task.when })} />
        <div className="grow" />
        <PriorityButton value={task.priority} onChange={p => set({ priority: p })} />
        <button className={`icon-btn ${task.locked || inLockedList ? 'on' : ''}`} disabled={inLockedList}
          title={inLockedList ? 'Locked with its list' : task.locked ? 'Remove lock' : 'Lock notes and checklist'}
          aria-label={task.locked ? 'Remove lock' : 'Lock task'} onClick={() => toggleTaskLock(task)}>
          {task.locked || inLockedList ? <Lock size={16} /> : <LockOpen size={16} />}
        </button>
        <button className="icon-btn" aria-label="Close" onClick={onClose}><X size={18} /></button>
      </div>
      <div className="detail-body">
        <input className="title-input" value={task.title} placeholder="Task name" onChange={e => set({ title: e.target.value })} aria-label="Title" />
        {task.veiled ? <LockedTaskContent task={task} /> : <>
        <textarea className="notes-input" value={task.notes} placeholder="Notes" onChange={e => set({ notes: e.target.value })} aria-label="Notes" />

        <span className="label">Checklist</span>
        {task.checklist.map(item => (
          <div key={item.id} className="checklist-item">
            <Checkbox round checked={item.done} onChange={() => { play(item.done ? 'uncheck' : 'tap'); set({ checklist: task.checklist.map(c => c.id === item.id ? { ...c, done: !c.done } : c) }); }} />
            <input value={item.title} onChange={e => set({ checklist: task.checklist.map(c => c.id === item.id ? { ...c, title: e.target.value } : c) })}
              style={item.done ? { color: 'var(--ink3)', textDecoration: 'line-through' } : undefined} />
            <button className="icon-btn" aria-label="Remove item" onClick={() => set({ checklist: task.checklist.filter(c => c.id !== item.id) })}><X size={14} /></button>
          </div>
        ))}
        <div className="checklist-item">
          <Plus size={16} color="var(--ink3)" style={{ margin: '0 2px' }} />
          <input value={newItem} placeholder="Add item" onChange={e => setNewItem(e.target.value)}
            onKeyDown={e => { if (e.key === 'Enter' && newItem.trim()) { set({ checklist: [...task.checklist, { id: Math.random().toString(36).slice(2), title: newItem.trim(), done: false }] }); setNewItem(''); } }} />
        </div>
        </>}

        <span className="label">List</span>
        <select className="field" value={task.listId ?? ''} onChange={e => moveTo(e.target.value || null)}>
          <option value="">No list</option>
          {lists.map(l => <option key={l.id} value={l.id}>{l.locked ? '🔒 ' : ''}{l.name}</option>)}
        </select>

        <span className="label">When</span>
        <div className="chips">
          {(['inbox', 'anytime', 'someday'] as const).map(w => (
            <button key={w} className={task.when === w ? 'on' : ''} onClick={() => set({ when: w })}>{w[0].toUpperCase() + w.slice(1)}</button>
          ))}
          <button onClick={() => set({ dueDate: todayKey(), when: 'anytime' })}>Today</button>
          <button onClick={() => set({ dueDate: dkey(addDays(today(), 1)), when: 'anytime' })}>Tomorrow</button>
        </div>

        <span className="label">Tags</span>
        <input className="field" value={task.tags.join(', ')} placeholder="work, errands" onChange={e => set({ tags: e.target.value.split(',').map(s => s.trim()).filter(Boolean) })} />

        <div className="divider" style={{ margin: '20px 0 10px' }} />
        <div className="row">
          <span className="tiny muted grow">Created {new Date(task.createdAt).toLocaleDateString()}</span>
          <button className="btn danger sm" onClick={() => { actions.deleteTask(task.id); onClose(); toast('Task deleted', () => actions.addTask(task)); }}><Trash2 size={14} /> Delete</button>
        </div>
      </div>
    </aside>
  );
}

export { ChevronRight };
