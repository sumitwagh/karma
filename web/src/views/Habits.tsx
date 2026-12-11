import { useMemo, useState } from 'react';
import { ArrowLeft, Check, ChevronLeft, ChevronRight, Flame, Crown, Pencil, Plus, Target, CalendarDays, Leaf, Trophy } from 'lucide-react';
import type { Habit } from '../lib/types';
import { actions, newHabit, useDB } from '../lib/store';
import { checkHabit } from '../lib/feedback';
import { MILESTONES, amount, bestStreak, completedDays, dailyTarget, effectiveStart, frequencyLabel, goalProgress, isDone, isScheduled, rate, streak } from '../lib/habits';
import { WEEKDAY_LETTER, addDays, dkey, parseKey, startOfMonth, startOfWeek, today, todayKey } from '../lib/dates';
import { play } from '../lib/sound';
import { Empty, Modal, Ring, Segmented, Stepper } from '../components/ui';

export function HabitsView({ selectedId, onSelect }: { selectedId: string | null; onSelect: (id: string | null) => void }) {
  const habits = useDB(d => d.habits);
  const [editing, setEditing] = useState<Habit | null>(null);
  const [showArchived, setShowArchived] = useState(false);
  const list = useMemo(() => habits.filter(h => h.archived === showArchived).sort((a, b) => a.order - b.order), [habits, showArchived]);
  const selected = habits.find(h => h.id === selectedId) ?? null;
  const tk = todayKey();
  const active = habits.filter(h => !h.archived && isScheduled(h, today()) && h.frequency !== 'weekly');
  const doneToday = active.filter(h => isDone(h, tk)).length;

  return (
    <div className="main">
      <div className={`pane ${selected ? 'hide-when-detail' : ''}`}>
        <div className="page">
          <div className="page-head">
            <h1>Habits</h1>
            <div className="grow" />
            {active.length > 0 && !showArchived && <span className="pill" style={{ background: 'var(--success-soft)', color: 'var(--success)' }}>{doneToday}/{active.length} today</span>}
            <button className="btn ghost sm" onClick={() => setShowArchived(s => !s)}>{showArchived ? 'Active' : 'Archived'}</button>
            <button className="btn primary sm" onClick={() => setEditing(newHabit())}><Plus size={15} /> New</button>
          </div>
          {list.length === 0 ? (
            <Empty icon={<Leaf size={30} />} color="var(--success)" title={showArchived ? 'No archived habits' : 'Plant your first habit'} text="Small, daily, kind to yourself.">
              {!showArchived && <button className="btn primary" style={{ background: 'var(--success)' }} onClick={() => setEditing(newHabit())}><Plus size={16} /> New Habit</button>}
            </Empty>
          ) : (
            <div className="habit-list">
              {list.map((h, i) => <HabitCard key={h.id} habit={h} index={i} selected={h.id === selectedId} onOpen={() => onSelect(h.id)} />)}
            </div>
          )}
        </div>
      </div>
      {selected && <HabitDetail habit={selected} onClose={() => onSelect(null)} onEdit={() => setEditing(selected)} />}
      {editing && <HabitEditor habit={editing} onClose={() => setEditing(null)} onDeleted={() => { setEditing(null); onSelect(null); }} />}
    </div>
  );
}

function HabitCard({ habit: h, selected, onOpen, index }: { habit: Habit; selected: boolean; onOpen: () => void; index: number }) {
  const tk = todayKey();
  const done = isDone(h, tk);
  const st = streak(h);
  const target = dailyTarget(h);
  const amt = amount(h, tk);
  const weekStart = startOfWeek(today(), useDB(d => d.settings.weekStartsOn));
  return (
    <div className={`habit-card ${selected ? 'selected' : ''}`} onClick={onOpen} style={{ animationDelay: `${index * 30}ms` }} role="button" tabIndex={0}
      onKeyDown={e => { if (e.key === 'Enter') onOpen(); }}>
      <div className="habit-icon" style={{ background: `color-mix(in srgb, ${h.color} 16%, transparent)` }}>{h.icon}</div>
      <div className="habit-main">
        <div className="name">{h.name}</div>
        <div className="sub">
          <span className="row" style={{ gap: 3, color: st > 0 ? 'var(--flame)' : undefined }}><Flame size={12} /> {st} {h.frequency === 'weekly' ? 'wk' : 'day'}{st === 1 ? '' : 's'}</span>
          <span className="truncate">{h.goalType === 'amount' ? `${amt}/${target} ${h.unit}` : frequencyLabel(h)}</span>
          {h.goalDays > 0 && <span>{completedDays(h)}/{h.goalDays} days</span>}
        </div>
      </div>
      <div className="week-dots" aria-hidden>
        {Array.from({ length: 7 }, (_, i) => {
          const d = addDays(weekStart, i);
          const k = dkey(d);
          const sched = isScheduled(h, d) || isDone(h, k);
          return (
            <div key={i} className={`week-dot ${k === tk ? 'today' : ''}`}>
              <span>{WEEKDAY_LETTER[d.getDay()]}</span>
              <i className={isDone(h, k) ? 'on' : !sched ? 'off' : ''} style={{ ['--c' as string]: h.color }} />
            </div>
          );
        })}
      </div>
      <button className={`habit-check ${done ? 'on' : ''}`} style={{ ['--c' as string]: h.color }} aria-label={done ? `Undo ${h.name}` : `Check in ${h.name}`}
        onClick={e => { e.stopPropagation(); checkHabit(h, tk, 'increment'); }}>
        {h.goalType === 'amount' && !done ? (
          <><Ring value={amt / target} color={h.color} size={44} stroke={3} /><span className="amt">{amt}</span></>
        ) : done ? <Check size={22} strokeWidth={3} /> : null}
      </button>
    </div>
  );
}

function HabitDetail({ habit: h, onClose, onEdit }: { habit: Habit; onClose: () => void; onEdit: () => void }) {
  const [month, setMonth] = useState(startOfMonth(today()));
  const weekStartsOn = useDB(d => d.settings.weekStartsOn);
  const [noteDay, setNoteDay] = useState<string | null>(null);
  const st = streak(h);
  const best = bestStreak(h);
  const r = rate(h, 30);
  const monthDone = Object.keys(h.logs).filter(k => { const d = parseKey(k); return d.getMonth() === month.getMonth() && d.getFullYear() === month.getFullYear() && isDone(h, k); }).length;

  const gridStart = startOfWeek(month, weekStartsOn);
  const days = Array.from({ length: 42 }, (_, i) => addDays(gridStart, i));
  const weeks = days[35].getMonth() !== month.getMonth() ? days.slice(0, 35) : days;
  const tk = todayKey();
  const start = effectiveStart(h);
  const status = h.achievedAt ? 'Achieved' : h.endDate && parseKey(h.endDate) < today() ? 'Ended' : h.goalDays ? 'In progress' : 'Ongoing';

  return (
    <aside className="detail-pane" style={{ width: 420 }} aria-label={`${h.name} details`}>
      <div className="detail-top">
        <button className="icon-btn" aria-label="Back" onClick={onClose}><ArrowLeft size={18} /></button>
        <div className="habit-icon" style={{ width: 34, height: 34, fontSize: 18, borderRadius: 10, background: `color-mix(in srgb, ${h.color} 16%, transparent)` }}>{h.icon}</div>
        <div className="grow">
          <div style={{ fontWeight: 600 }} className="truncate">{h.name}</div>
          <div className="tiny muted truncate">{h.description || frequencyLabel(h)}</div>
        </div>
        <button className="icon-btn" aria-label="Edit habit" onClick={onEdit}><Pencil size={16} /></button>
      </div>
      <div className="detail-body" style={{ gap: 14 }}>
        <div className="stats-row" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
          <div className="stat"><div className="v" style={{ color: 'var(--flame)' }}>{st}</div><div className="l">Current streak</div></div>
          <div className="stat"><div className="v">{best}</div><div className="l">Longest streak</div></div>
          <div className="stat"><div className="v">{completedDays(h)}</div><div className="l">Total check-ins</div></div>
          <div className="stat"><div className="v">{Math.round(r * 100)}%</div><div className="l">30-day rate</div></div>
        </div>

        {/* Calendar */}
        <div className="card">
          <div className="row" style={{ marginBottom: 10 }}>
            <b className="grow">{month.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}</b>
            <span className="tiny muted">{monthDone} done</span>
            <button className="icon-btn" aria-label="Previous month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() - 1, 1))}><ChevronLeft size={16} /></button>
            <button className="icon-btn" aria-label="Next month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() + 1, 1))}><ChevronRight size={16} /></button>
          </div>
          <div className="cal-grid" style={{ ['--c' as string]: h.color }}>
            {Array.from({ length: 7 }, (_, i) => <div key={i} className="dow">{WEEKDAY_LETTER[(i + weekStartsOn) % 7]}</div>)}
            {weeks.map(d => {
              const k = dkey(d);
              if (d.getMonth() !== month.getMonth()) return <div key={k} />;
              const future = k > tk;
              const done = isDone(h, k);
              const part = !done && amount(h, k) > 0;
              const sched = isScheduled(h, d) || d < start;
              return (
                <button key={k} className={`cal-day ${done ? 'done' : ''} ${part ? 'partial' : ''} ${k === tk ? 'today' : ''} ${!sched ? 'unsched' : ''} ${future ? 'future' : ''}`}
                  aria-label={`${d.toDateString()}${done ? ', done' : ''}`} title={h.notes[k] || undefined}
                  onClick={() => checkHabit(h, k, 'toggle')} onContextMenu={e => { e.preventDefault(); setNoteDay(k); }}>
                  {d.getDate()}
                </button>
              );
            })}
          </div>
          <div className="tiny muted" style={{ marginTop: 10 }}>Tap a day to check in or undo. Right-click to add a note.</div>
        </div>

        {/* Goal */}
        <div className="card">
          <h3><Target size={15} /> Goal <span className="pill" style={{ marginLeft: 'auto', background: h.achievedAt ? 'var(--success-soft)' : undefined, color: h.achievedAt ? 'var(--success)' : undefined }}>{status}</span></h3>
          {h.goalDays > 0 ? (
            <>
              <div className="row" style={{ marginBottom: 6 }}>
                <span className="grow">{completedDays(h)} of {h.goalDays} days</span>
                <b>{Math.round(goalProgress(h) * 100)}%</b>
              </div>
              <div className="progress-bar" style={{ ['--c' as string]: h.color }}><div style={{ width: `${goalProgress(h) * 100}%` }} /></div>
            </>
          ) : <div className="muted tiny">No end goal. A practice for its own sake.</div>}
          <div className="row tiny muted" style={{ marginTop: 12, gap: 14, flexWrap: 'wrap' }}>
            <span className="row" style={{ gap: 4 }}><CalendarDays size={12} /> Since {start.toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</span>
            {h.endDate && <span>Until {parseKey(h.endDate).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}</span>}
            <span>{h.goalType === 'amount' ? `${h.target} ${h.unit} a day` : frequencyLabel(h)}</span>
          </div>
        </div>

        {/* Milestones */}
        <div className="card">
          <h3><Trophy size={15} /> Milestones</h3>
          <div className="badges">
            {MILESTONES.slice(0, 8).map(m => (
              <div key={m} className={`badge ${best >= m ? 'earned' : ''}`}><div className="medal">{m}</div>{best >= m ? 'Earned' : `${m} days`}</div>
            ))}
          </div>
          <div className="tiny muted" style={{ marginTop: 10 }}><Crown size={11} /> Rest days you didn't schedule never break a streak.</div>
        </div>
      </div>
      {noteDay && (
        <Modal title={parseKey(noteDay).toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' })} onClose={() => setNoteDay(null)}>
          <NoteEditor habit={h} day={noteDay} onDone={() => setNoteDay(null)} />
        </Modal>
      )}
    </aside>
  );
}

function NoteEditor({ habit, day, onDone }: { habit: Habit; day: string; onDone: () => void }) {
  const [text, setText] = useState(habit.notes[day] ?? '');
  return (
    <>
      <span className="label">Note</span>
      <textarea className="field" autoFocus value={text} onChange={e => setText(e.target.value)} placeholder="How did it go?" />
      <div className="row" style={{ marginTop: 12, justifyContent: 'flex-end' }}>
        <button className="btn primary" onClick={() => { actions.setHabitNote(habit.id, day, text); onDone(); }}>Save</button>
      </div>
    </>
  );
}

const EMOJI: Record<string, string[]> = {
  Health: ['💧', '🍎', '🥗', '💊', '😴', '🦷', '🥛', '🍵'],
  Fitness: ['🏃', '🚶', '🧘', '🏋️', '🚴', '🏊', '⛹️', '🤸'],
  Mind: ['📖', '✍️', '🧠', '🎧', '🙏', '🌅', '📵', '🕯️'],
  Work: ['💻', '📚', '🎯', '📈', '💰', '🗂️', '📝', '⏰'],
  Life: ['🌱', '🏠', '🧹', '🍳', '🐶', '❤️', '🎸', '🎨'],
};
const COLORS = ['#2F7FA6', '#2F8F5B', '#D9662A', '#C2412D', '#7E5BA6', '#C75B8A', '#2F7FA6', '#C9912A', '#6B6455'];
const GOAL_PRESETS = [0, 7, 21, 30, 66, 100, 365];

export function HabitEditor({ habit, onClose, onDeleted }: { habit: Habit; onClose: () => void; onDeleted: () => void }) {
  const [h, setH] = useState<Habit>(habit);
  const exists = useDB(d => d.habits.some(x => x.id === habit.id));
  const set = (p: Partial<Habit>) => setH(x => ({ ...x, ...p }));
  const [cat, setCat] = useState('Health');
  const save = () => {
    if (!h.name.trim()) return;
    actions.saveHabit({ ...h, name: h.name.trim(), weekdays: h.weekdays.length ? h.weekdays : [0, 1, 2, 3, 4, 5, 6] });
    play('success');
    onClose();
  };
  return (
    <Modal title={exists ? 'Edit Habit' : 'Create Habit'} onClose={onClose}
      action={<button className="btn primary sm" disabled={!h.name.trim()} style={{ opacity: h.name.trim() ? 1 : 0.4 }} onClick={save}>Save</button>}>
      <div className="row" style={{ gap: 12, marginTop: 14 }}>
        <div className="habit-icon" style={{ background: `color-mix(in srgb, ${h.color} 16%, transparent)`, width: 52, height: 52, fontSize: 26 }}>{h.icon}</div>
        <input className="field" style={{ height: 44, fontSize: 16 }} autoFocus value={h.name} placeholder="Habit name, e.g. Meditate" onChange={e => set({ name: e.target.value })}
          onKeyDown={e => { if (e.key === 'Enter') save(); }} aria-label="Habit name" />
      </div>
      <span className="label">Description</span>
      <input className="field" value={h.description} placeholder="Why it matters (optional)" onChange={e => set({ description: e.target.value })} />

      <span className="label">Icon</span>
      <div style={{ marginBottom: 8 }}><Segmented value={cat} onChange={setCat} options={Object.keys(EMOJI).map(k => ({ value: k, label: k }))} /></div>
      <div className="emoji-grid">
        {EMOJI[cat].map(e => <button key={e} className={h.icon === e ? 'on' : ''} onClick={() => set({ icon: e })} aria-label={`Icon ${e}`}>{e}</button>)}
      </div>
      <span className="label">Colour</span>
      <div className="swatches">
        {COLORS.map(c => <button key={c} className={`swatch ${h.color === c ? 'on' : ''}`} style={{ background: c }} onClick={() => set({ color: c })} aria-label={`Colour ${c}`} />)}
      </div>

      <span className="label">Frequency</span>
      <Segmented value={h.frequency} onChange={v => set({ frequency: v })}
        options={[{ value: 'daily', label: 'Daily' }, { value: 'specificDays', label: 'Specific days' }, { value: 'weekly', label: 'Weekly' }]} />
      {h.frequency === 'specificDays' && (
        <div className="weekday-pick" style={{ marginTop: 10 }}>
          {[1, 2, 3, 4, 5, 6, 0].map(d => (
            <button key={d} className={h.weekdays.includes(d) ? 'on' : ''} aria-pressed={h.weekdays.includes(d)}
              onClick={() => set({ weekdays: h.weekdays.includes(d) ? h.weekdays.filter(x => x !== d) : [...h.weekdays, d] })}>{WEEKDAY_LETTER[d]}</button>
          ))}
        </div>
      )}
      {h.frequency === 'weekly' && (
        <div className="row" style={{ marginTop: 10 }}><span className="grow">Times per week</span><Stepper value={h.timesPerWeek} min={1} max={7} onChange={v => set({ timesPerWeek: v })} /></div>
      )}

      <span className="label">Daily goal</span>
      <Segmented value={h.goalType} onChange={v => set({ goalType: v, target: v === 'all' ? 1 : Math.max(2, h.target) })}
        options={[{ value: 'all', label: 'Achieve it all' }, { value: 'amount', label: 'Reach an amount' }]} />
      {h.goalType === 'amount' && (
        <div className="row" style={{ marginTop: 10 }}>
          <Stepper value={h.target} min={1} max={999} onChange={v => set({ target: v })} />
          <input className="field" style={{ flex: 1 }} value={h.unit} placeholder="unit, e.g. glasses" onChange={e => set({ unit: e.target.value })} />
        </div>
      )}

      <span className="label">Goal days</span>
      <div className="chips">
        {GOAL_PRESETS.map(g => <button key={g} className={h.goalDays === g ? 'on' : ''} onClick={() => set({ goalDays: g, achievedAt: null })}>{g === 0 ? 'Forever' : `${g} days`}</button>)}
      </div>

      <div className="row" style={{ gap: 12 }}>
        <div className="grow"><span className="label">Start date</span><input type="date" className="field" value={h.startDate} max={todayKey()} onChange={e => e.target.value && set({ startDate: e.target.value })} /></div>
        <div className="grow"><span className="label">End date</span><input type="date" className="field" value={h.endDate ?? ''} min={h.startDate} onChange={e => set({ endDate: e.target.value || null })} /></div>
      </div>

      {exists && (
        <div className="row" style={{ marginTop: 22, justifyContent: 'space-between' }}>
          <button className="btn" onClick={() => { actions.saveHabit({ ...h, archived: !h.archived }); onClose(); }}>{h.archived ? 'Unarchive' : 'Archive'}</button>
          <button className="btn danger" onClick={() => { if (confirm(`Delete “${h.name}” and its history?`)) { actions.deleteHabit(h.id); onDeleted(); } }}>Delete</button>
        </div>
      )}
    </Modal>
  );
}
