import { useMemo, useRef, useState } from 'react';
import { ArrowUpDown, Calendar, CalendarClock, ChevronRight, Inbox, Layers, Archive, BookCheck, Plus, Star, Trash2, X, ListChecks, Sun } from 'lucide-react';
import type { Priority, Task } from '../lib/types';
import { actions, useDB } from '../lib/store';
import { parseQuickAdd } from '../lib/quickadd';
import { addDays, diffDays, dkey, parseKey, relativeLabel, today, todayKey } from '../lib/dates';
import { play } from '../lib/sound';
import { toast, checkHabit } from '../lib/feedback';
import { ManifestMiniWidgets } from '../components/ManifestWidgets';
import { activeOn, isDone, dailyTarget, amount } from '../lib/habits';
import { Checkbox, Empty, PriorityButton, PriorityFlag } from '../components/ui';

export type SmartList = 'inbox' | 'today' | 'upcoming' | 'anytime' | 'someday' | 'logbook';
export type ListSel = { kind: 'smart'; id: SmartList } | { kind: 'list'; id: string };

export const SMART: { id: SmartList; name: string; icon: typeof Inbox; color: string }[] = [
  { id: 'inbox', name: 'Inbox', icon: Inbox, color: '#4772FA' },
  { id: 'today', name: 'Today', icon: Star, color: '#F5A524' },
  { id: 'upcoming', name: 'Upcoming', icon: CalendarClock, color: '#E5484D' },
  { id: 'anytime', name: 'Anytime', icon: Layers, color: '#0EA5E9' },
  { id: 'someday', name: 'Someday', icon: Archive, color: '#A1887F' },
  { id: 'logbook', name: 'Logbook', icon: BookCheck, color: '#22A35A' },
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

export function listCount(tasks: Task[], sel: ListSel) {
  if (sel.kind === 'smart' && sel.id === 'logbook') return 0;
  return filterTasks(tasks, sel).length;
}

type Group = { key: string; title: string; tasks: Task[]; tone?: 'danger' };

export function TasksView({ sel, selectedId, onSelect }: { sel: ListSel; selectedId: string | null; onSelect: (id: string | null) => void }) {
  const tasks = useDB(d => d.tasks);
  const lists = useDB(d => d.lists);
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
        {sel.kind === 'list' && (
          <button className="icon-btn" title="Delete list" aria-label="Delete list" onClick={() => { if (confirm(`Delete “${title}”? Its tasks move to Anytime.`)) actions.deleteList(sel.id); }}>
            <Trash2 size={16} />
          </button>
        )}
      </div>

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
    </div>
  );
}

function TaskRow({ task: t, selected, onSelect, onToggle }: { task: Task; selected: boolean; onSelect: () => void; onToggle: () => void }) {
  const lists = useDB(d => d.lists);
  const list = lists.find(l => l.id === t.listId);
  const due = t.dueDate ? diffDays(parseKey(t.dueDate), today()) : null;
  const doneItems = t.checklist.filter(c => c.done).length;
  const hasMeta = !!t.dueDate || !!list || t.checklist.length > 0 || t.tags.length > 0;
  return (
    <div className={`task-row two ${t.completedAt ? 'done' : ''} ${selected ? 'selected' : ''}`} onClick={onSelect} role="button" tabIndex={0}
      onKeyDown={e => { if (e.key === 'Enter') onSelect(); if (e.key === ' ') { e.preventDefault(); onToggle(); } }}>
      <Checkbox checked={!!t.completedAt} onChange={onToggle} priority={t.priority} label={`Complete ${t.title}`} />
      <div className="body">
        <span className="title">{t.title || 'Untitled'}</span>
        {t.notes && !t.completedAt && <span className="notes">{t.notes}</span>}
        {hasMeta && (
          <span className="meta-line">
            {t.dueDate && (
              <span className={t.completedAt ? '' : due! < 0 ? 'overdue' : due === 0 ? 'today' : 'future'}>
                <Calendar size={11} /> {relativeLabel(t.dueDate).replace(' days overdue', 'd overdue')}{t.dueTime ? ` · ${t.dueTime}` : ''}
              </span>
            )}
            {list && <span><i className="dot" style={{ background: list.color }} />{list.name}</span>}
            {t.checklist.length > 0 && <span><ListChecks size={11} /> {doneItems}/{t.checklist.length}</span>}
            {t.tags.slice(0, 2).map(tag => <span key={tag}>#{tag}</span>)}
          </span>
        )}
      </div>
      {t.priority > 0 && !t.completedAt && <span className="flag-slot"><PriorityFlag p={t.priority} size={13} /></span>}
    </div>
  );
}

function QuickAdd({ sel }: { sel: ListSel }) {
  const [text, setText] = useState('');
  const [prio, setPrio] = useState<Priority>(0);
  const [picked, setPicked] = useState<string | null>(null);
  const ref = useRef<HTMLInputElement>(null);
  const dateRef = useRef<HTMLInputElement>(null);
  const parsed = text ? parseQuickAdd(text) : null;
  const due = picked ?? parsed?.dueDate ?? null;
  const submit = () => {
    if (!parsed?.title) return;
    const base: Partial<Task> = { title: parsed.title, priority: parsed.priority ?? prio, tags: parsed.tags, dueDate: due, dueTime: picked ? null : parsed.dueTime ?? null };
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
      <label className={`date-chip ${due ? 'set' : ''}`} title="Deadline" onClick={() => { try { dateRef.current?.showPicker(); } catch { /* older browsers open on focus */ } }}>
        <Calendar size={due ? 12 : 16} />
        {due && <span>{relativeLabel(due)}{!picked && parsed?.dueTime ? ` ${parsed.dueTime}` : ''}</span>}
        <input ref={dateRef} type="date" aria-label="Deadline" value={due ?? ''} onChange={e => setPicked(e.target.value || null)} />
      </label>
      {picked && <button className="icon-btn" style={{ width: 24, height: 24 }} aria-label="Clear deadline" onClick={() => setPicked(null)}><X size={13} /></button>}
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
  return (
    <aside className="detail-pane" aria-label="Task details">
      <div className="detail-top">
        <Checkbox checked={!!task.completedAt} priority={task.priority} onChange={() => { play(task.completedAt ? 'uncheck' : 'check'); actions.toggleTask(task.id); }} />
        <input type="date" className="chip-btn" style={{ border: 0 }} value={task.dueDate ?? ''} aria-label="Due date"
          onChange={e => set({ dueDate: e.target.value || null, when: e.target.value ? 'anytime' : task.when })} />
        {task.dueDate && <input type="time" className="chip-btn" style={{ border: 0 }} value={task.dueTime ?? ''} aria-label="Due time" onChange={e => set({ dueTime: e.target.value || null })} />}
        <div className="grow" />
        <PriorityButton value={task.priority} onChange={p => set({ priority: p })} />
        <button className="icon-btn" aria-label="Close" onClick={onClose}><X size={18} /></button>
      </div>
      <div className="detail-body">
        <input className="title-input" value={task.title} placeholder="Task name" onChange={e => set({ title: e.target.value })} aria-label="Title" />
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

        <span className="label">List</span>
        <select className="field" value={task.listId ?? ''} onChange={e => set({ listId: e.target.value || null, when: e.target.value ? 'anytime' : task.when })}>
          <option value="">No list</option>
          {lists.map(l => <option key={l.id} value={l.id}>{l.name}</option>)}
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
