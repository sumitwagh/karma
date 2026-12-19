import { useEffect, useSyncExternalStore } from 'react';
import { isHiddenTask } from '../lib/lockbox';
import { Pause, Play, RotateCcw, SkipForward } from 'lucide-react';
import { actions, getDB, useDB } from '../lib/store';
import { play } from '../lib/sound';
import { celebrate } from '../lib/feedback';
import { totals } from '../lib/stats';
import { todayKey } from '../lib/dates';

type Phase = 'focus' | 'short' | 'long';
interface TimerState { phase: Phase; running: boolean; endsAt: number; remaining: number; done: number; taskId: string | null }

const minutesFor = (p: Phase) => { const s = getDB().settings; return p === 'focus' ? s.focusMinutes : p === 'short' ? s.shortBreak : s.longBreak; };

let state: TimerState = { phase: 'focus', running: false, endsAt: 0, remaining: minutesFor('focus') * 60, done: 0, taskId: null };
const subs = new Set<() => void>();
const emit = () => subs.forEach(f => f());
const setState = (p: Partial<TimerState>) => { state = { ...state, ...p }; emit(); };

export const timer = {
  start() { setState({ running: true, endsAt: Date.now() + state.remaining * 1000 }); play('tap'); },
  pause() { setState({ running: false, remaining: Math.max(0, Math.round((state.endsAt - Date.now()) / 1000)) }); play('tap'); },
  reset() { setState({ running: false, remaining: minutesFor(state.phase) * 60 }); },
  skip() { finish(false); },
  setPhase(p: Phase) { setState({ phase: p, running: false, remaining: minutesFor(p) * 60 }); },
  setTask(id: string | null) { setState({ taskId: id }); },
};

function finish(completed: boolean) {
  const s = getDB().settings;
  const wasFocus = state.phase === 'focus';
  const elapsedMin = Math.round((minutesFor(state.phase) * 60 - Math.max(0, (state.endsAt - Date.now()) / 1000)) / 60);
  if (wasFocus && (completed || elapsedMin >= 1)) actions.addFocus(completed ? minutesFor('focus') : elapsedMin, 'focus', completed, state.taskId);
  const done = wasFocus && completed ? state.done + 1 : state.done;
  const next: Phase = wasFocus ? (done > 0 && done % s.longBreakEvery === 0 ? 'long' : 'short') : 'focus';
  setState({ phase: next, done, running: false, remaining: minutesFor(next) * 60 });
  if (completed) {
    if (wasFocus) celebrate({ title: 'Focus complete', message: 'You gave it your full attention. Now rest.', emoji: '🌿', big: false });
    else play('chime', false);
    if (!wasFocus || s.autoStartBreaks) timer.start();
    if (typeof Notification !== 'undefined' && Notification.permission === 'granted' && document.hidden) {
      new Notification(wasFocus ? 'Focus complete' : 'Break over', { body: wasFocus ? 'Time for a break.' : 'Ready for the next session?', icon: '/icon-192.png' });
    }
  }
}

// One global tick so the timer keeps running while you switch views.
setInterval(() => {
  if (!state.running) return;
  const left = Math.max(0, Math.round((state.endsAt - Date.now()) / 1000));
  if (left <= 0) finish(true);
  else if (left !== state.remaining) setState({ remaining: left });
}, 250);

let lastDurKey = '';

export function useTimer() { return useSyncExternalStore(cb => { subs.add(cb); return () => subs.delete(cb); }, () => state); }

export const fmtTime = (s: number) => `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;

export function FocusView() {
  const t = useTimer();
  const db = useDB(d => d);
  const tasks = db.tasks.filter(x => !isHiddenTask(x) && !x.completedAt && (x.dueDate === null || x.dueDate <= todayKey()));
  const total = minutesFor(t.phase) * 60;
  const progress = 1 - t.remaining / total;
  const color = t.phase === 'focus' ? 'var(--flame)' : 'var(--success)';
  const tot = totals(db);
  const durKey = `${db.settings.focusMinutes}/${db.settings.shortBreak}/${db.settings.longBreak}`;
  useEffect(() => {
    // Only reset an idle timer when the durations themselves change.
    if (lastDurKey !== durKey) { if (lastDurKey && !state.running) timer.reset(); lastDurKey = durKey; }
  }, [durKey]);

  useEffect(() => { document.title = t.running ? `${fmtTime(t.remaining)} · Karma` : 'Karma'; }, [t.running, t.remaining]);

  const R = 46, C = 2 * Math.PI * R;
  return (
    <div className="page">
      <div className="page-head"><h1>Focus</h1></div>
      <div className="focus-wrap">
        <div className="segmented">
          {(['focus', 'short', 'long'] as Phase[]).map(p => (
            <button key={p} className={t.phase === p ? 'on' : ''} onClick={() => timer.setPhase(p)}>{p === 'focus' ? 'Focus' : p === 'short' ? 'Short break' : 'Long break'}</button>
          ))}
        </div>
        <div className="timer">
          <svg viewBox="0 0 100 100">
            <circle cx="50" cy="50" r={R} fill="none" stroke="var(--dot)" strokeWidth="2.5" />
            <circle cx="50" cy="50" r={R} fill="none" stroke={color} strokeWidth="2.5" strokeLinecap="round" strokeDasharray={C} strokeDashoffset={C * (1 - progress)} style={{ transition: 'stroke-dashoffset 0.3s linear' }} />
          </svg>
          <div>
            <div className="time">{fmtTime(t.remaining)}</div>
            <div className="phase">{t.phase === 'focus' ? `Session ${t.done + 1}` : 'Breathe'}</div>
          </div>
        </div>
        <div className="row" style={{ gap: 12 }}>
          <button className="icon-btn" style={{ width: 46, height: 46, borderRadius: 23, background: 'var(--fill)' }} aria-label="Reset" onClick={timer.reset}><RotateCcw size={18} /></button>
          <button className="btn primary" style={{ height: 56, width: 140, borderRadius: 28, fontSize: 16, background: color }} onClick={t.running ? timer.pause : timer.start}>
            {t.running ? <><Pause size={18} /> Pause</> : <><Play size={18} /> {t.remaining < total ? 'Resume' : 'Start'}</>}
          </button>
          <button className="icon-btn" style={{ width: 46, height: 46, borderRadius: 23, background: 'var(--fill)' }} aria-label="Skip" onClick={timer.skip}><SkipForward size={18} /></button>
        </div>
        <select className="field" style={{ maxWidth: 360 }} value={t.taskId ?? ''} onChange={e => timer.setTask(e.target.value || null)} aria-label="Focus on task">
          <option value="">Focus on… (optional)</option>
          {tasks.map(x => <option key={x.id} value={x.id}>{x.title}</option>)}
        </select>
        <div className="stats-row" style={{ width: '100%', maxWidth: 560 }}>
          <div className="stat"><div className="v">{tot.pomosToday}</div><div className="l">Today's pomos</div></div>
          <div className="stat"><div className="v">{tot.focusToday}m</div><div className="l">Today's focus</div></div>
          <div className="stat"><div className="v">{tot.pomosTotal}</div><div className="l">Total pomos</div></div>
          <div className="stat"><div className="v">{Math.floor(tot.focusTotal / 60)}h {tot.focusTotal % 60}m</div><div className="l">Total focus</div></div>
        </div>
      </div>
    </div>
  );
}
