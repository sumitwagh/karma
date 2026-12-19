import { Suspense, lazy, useEffect, useMemo, useState } from 'react';
import { BarChart3, BookOpen, Calendar, CheckSquare, Leaf, Lock, Plus, Settings as Gear, Sparkles, Timer, X } from 'lucide-react';
import { actions, useDB } from './lib/store';
import { play } from './lib/sound';
import { KarmaAppIcon, KarmaMark } from './components/ui';
import { CelebrationOverlay, Toasts } from './components/Overlays';
import { AuthSheet, CloudStatus, MergeDialog, RecoverySheet } from './views/Account';
import { initAuth, openAuth } from './cloud/auth';
import { cloudConfigured } from './cloud/config';
import { SMART, TaskDetail, TasksView, listCount, type ListSel } from './views/Tasks';
import { HabitsView } from './views/Habits';
import { CalendarView } from './views/Calendar';
import { FocusView, fmtTime, useTimer } from './views/Focus';
import { MEANING, SHLOKA, TAGLINE } from './lib/brand';
import { LockSheets, useVisibleTasks } from './views/Locks';
import { isHiddenTask, useLockbox } from './lib/lockbox';
const BooksView = lazy(() => import('./views/Books').then(m => ({ default: m.BooksView })));
const ManifestView = lazy(() => import('./views/Manifest').then(m => ({ default: m.ManifestView })));
import './lib/vault';
const StatsView = lazy(() => import('./views/Stats').then(m => ({ default: m.StatsView })));
const SettingsView = lazy(() => import('./views/Settings').then(m => ({ default: m.SettingsView })));

type View = 'tasks' | 'calendar' | 'habits' | 'manifest' | 'books' | 'focus' | 'stats' | 'settings';
const NAV: { id: View; name: string; icon: typeof CheckSquare }[] = [
  { id: 'tasks', name: 'Tasks', icon: CheckSquare },
  { id: 'calendar', name: 'Calendar', icon: Calendar },
  { id: 'habits', name: 'Habits', icon: Leaf },
  { id: 'manifest', name: 'Manifest', icon: Sparkles },
  { id: 'books', name: 'Books', icon: BookOpen },
  { id: 'focus', name: 'Focus', icon: Timer },
  { id: 'stats', name: 'Statistics', icon: BarChart3 },
];

function readHash(): { view: View; sel: ListSel; manifest: string | null } {
  const [, v, a, b] = location.hash.split('/');
  const view = (NAV.some(n => n.id === v) || v === 'settings' ? v : 'tasks') as View;
  const sel: ListSel = a === 'list' && b ? { kind: 'list', id: b } : { kind: 'smart', id: (SMART.some(s => s.id === a) ? a : 'today') as never };
  return { view, sel, manifest: view === 'manifest' && a ? a : null };
}

function useTheme() {
  const theme = useDB(d => d.settings.theme);
  useEffect(() => {
    const mq = matchMedia('(prefers-color-scheme: dark)');
    const apply = () => {
      const dark = theme === 'dark' || (theme === 'system' && mq.matches);
      document.documentElement.dataset.theme = dark ? 'dark' : 'light';
      document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#1e1e1e' : '#ffffff');
    };
    apply();
    mq.addEventListener('change', apply);
    return () => mq.removeEventListener('change', apply);
  }, [theme]);
}

export default function App() {
  useTheme();
  const initial = useMemo(readHash, []);
  const [view, setView] = useState<View>(initial.view);
  const [sel, setSel] = useState<ListSel>(initial.sel);
  const [taskId, setTaskId] = useState<string | null>(null);
  const [habitId, setHabitId] = useState<string | null>(null);
  const [manifestId, setManifestId] = useState<string | null>(initial.manifest);
  const tasks = useVisibleTasks();
  const badgeOn = useDB(d => d.settings.badge);

  // Accounts & sync: restores a saved session and handles email links (confirm / reset).
  useEffect(() => { initAuth(); }, []);

  // App-icon badge for the installed web app (Chrome/Edge/Safari PWAs): today + overdue.
  useEffect(() => {
    const nav = navigator as Navigator & { setAppBadge?: (n?: number) => Promise<void>; clearAppBadge?: () => Promise<void> };
    if (!nav.setAppBadge) return;
    const tk = new Date().toISOString().slice(0, 10);
    // Today + overdue + Inbox, matching the iPhone/Mac default.
    const n = badgeOn ? tasks.filter(t => !t.completedAt && ((t.dueDate && t.dueDate <= tk) || (!t.dueDate && t.when === 'inbox' && !t.listId))).length : 0;
    (n > 0 ? nav.setAppBadge(n) : nav.clearAppBadge?.())?.catch(() => {});
  }, [tasks, badgeOn]);

  // Widget links (#/manifest/<id>) and back/forward.
  useEffect(() => {
    const onHash = () => { const h = readHash(); if (h.view === 'manifest') { setView('manifest'); setManifestId(h.manifest); } };
    addEventListener('hashchange', onHash);
    return () => removeEventListener('hashchange', onHash);
  }, []);
  const onboarded = useDB(d => d.settings.onboarded);
  const timer = useTimer();

  useEffect(() => {
    const h = view === 'tasks' ? `#/tasks/${sel.kind === 'list' ? `list/${sel.id}` : sel.id}` : view === 'manifest' && manifestId ? `#/manifest/${manifestId}` : `#/${view}`;
    if (location.hash !== h) history.replaceState(null, '', h);
  }, [view, sel, manifestId]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement;
      if (t.closest('input, textarea, select, [contenteditable]')) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const map: Record<string, View> = { '1': 'tasks', '2': 'calendar', '3': 'habits', '4': 'manifest', '5': 'books', '6': 'focus', '7': 'stats', ',': 'settings' };
      if (map[e.key]) { go(map[e.key]); e.preventDefault(); }
      if (e.key === 'n' && view === 'tasks') { (document.querySelector('.quick-add input') as HTMLInputElement | null)?.focus(); e.preventDefault(); }
      if (e.key === 'Escape') { setTaskId(null); setHabitId(null); setManifestId(null); }
    };
    addEventListener('keydown', onKey);
    return () => removeEventListener('keydown', onKey);
  });

  const go = (v: View) => { setView(v); setTaskId(null); setHabitId(null); setManifestId(null); play('tap'); };

  return (
    <div className="app">
      <nav className="rail" aria-label="Main">
        <div className="brand" title={TAGLINE}><KarmaMark size={26} ring="var(--ink)" /></div>
        {NAV.map(n => (
          <button key={n.id} className={`rail-btn ${view === n.id ? 'active' : ''}`} title={n.name} aria-label={n.name} aria-current={view === n.id} onClick={() => go(n.id)}>
            <n.icon size={19} />
          </button>
        ))}
        <div className="spacer" />
        {timer.running && <button className="rail-btn" title="Focus running" onClick={() => go('focus')} style={{ fontSize: 10, fontWeight: 700, color: 'var(--flame)', width: 46 }}>{fmtTime(timer.remaining)}</button>}
        <CloudStatus />
        <button className={`rail-btn ${view === 'settings' ? 'active' : ''}`} title="Settings" aria-label="Settings" onClick={() => go('settings')}><Gear size={19} /></button>
      </nav>

      {view === 'tasks' && <ListsSidebar sel={sel} onSelect={s => { setSel(s); setTaskId(null); }} />}

      <main className="main">
        {view === 'tasks' && (
          <>
            <div className="pane">
              <MobileListPicker sel={sel} onSelect={s => { setSel(s); setTaskId(null); }} />
              <TasksView sel={sel} selectedId={taskId} onSelect={setTaskId} />
            </div>
            {taskId && <TaskDetail key={taskId} id={taskId} onClose={() => setTaskId(null)} />}
          </>
        )}
        {view === 'calendar' && (
          <>
            <div className="pane"><CalendarView onOpenTask={setTaskId} /></div>
            {taskId && <TaskDetail key={taskId} id={taskId} onClose={() => setTaskId(null)} />}
          </>
        )}
        {view === 'habits' && <HabitsView selectedId={habitId} onSelect={setHabitId} />}
        {view === 'manifest' && <Suspense fallback={<div className="pane" />}><ManifestView selectedId={manifestId} onSelect={setManifestId} /></Suspense>}
        {view === 'books' && <Suspense fallback={<div className="pane" />}><BooksView /></Suspense>}
        {view === 'focus' && <div className="pane"><FocusView /></div>}
        <Suspense fallback={<div className="pane" />}>
          {view === 'stats' && <div className="pane"><StatsView /></div>}
          {view === 'settings' && <div className="pane"><SettingsView /></div>}
        </Suspense>
      </main>

      <nav className="tabbar" aria-label="Main">
        {[...NAV.filter(n => n.id !== 'stats'), { id: 'settings' as View, name: 'Settings', icon: Gear }].map(n => (
          <button key={n.id} className={`tab ${view === n.id ? 'active' : ''}`} onClick={() => go(n.id)} aria-current={view === n.id}>
            <n.icon size={21} />{n.name}
          </button>
        ))}
      </nav>

      <CelebrationOverlay />
      <Toasts />
      {!onboarded && <Onboarding />}
      <AuthSheet />
      <RecoverySheet />
      <MergeDialog />
      <LockSheets />
    </div>
  );
}

function ListsSidebar({ sel, onSelect }: { sel: ListSel; onSelect: (s: ListSel) => void }) {
  const tasks = useVisibleTasks();
  const lists = useDB(d => d.lists);
  const unlocked = useLockbox().unlocked;
  const allTasks = useDB(d => d.tasks);
  const [adding, setAdding] = useState(false);
  const [name, setName] = useState('');
  const COLORS = ['#4A6B12', '#B5652B', '#2F8F5B', '#C75B8A', '#2F7FA6', '#C9912A'];
  return (
    <aside className="sidebar desktop" aria-label="Lists">
      {SMART.map(s => {
        const n = listCount(tasks, { kind: 'smart', id: s.id });
        return (
          <button key={s.id} className={`side-item ${sel.kind === 'smart' && sel.id === s.id ? 'active' : ''}`} onClick={() => onSelect({ kind: 'smart', id: s.id })}>
            <s.icon size={16} color={s.color} />{s.name}{n > 0 && <span className="count">{n}</span>}
          </button>
        );
      })}
      <div className="side-head">Lists <button className="icon-btn" style={{ width: 22, height: 22 }} aria-label="New list" onClick={() => setAdding(true)}><Plus size={14} /></button></div>
      {lists.map(l => {
        const n = listCount(tasks, { kind: 'list', id: l.id });
        const sealed = l.locked && allTasks.some(t => t.listId === l.id && isHiddenTask(t));
        return (
          <button key={l.id} className={`side-item ${sel.kind === 'list' && sel.id === l.id ? 'active' : ''}`} onClick={() => onSelect({ kind: 'list', id: l.id })}>
            <i style={{ width: 10, height: 10, borderRadius: 3, background: l.color, margin: '0 3px', flex: 'none' }} /><span className="truncate">{l.name}</span>
            {l.locked && (!unlocked || sealed)
              ? <span className="count" aria-label="Locked"><Lock size={12} /></span>
              : n > 0 && <span className="count">{n}</span>}
          </button>
        );
      })}
      {adding && (
        <div className="row" style={{ padding: '4px 6px' }}>
          <input className="field" style={{ height: 32 }} autoFocus value={name} placeholder="List name" onChange={e => setName(e.target.value)}
            onKeyDown={e => {
              if (e.key === 'Enter' && name.trim()) { const l = actions.addList(name.trim(), COLORS[lists.length % COLORS.length]); setName(''); setAdding(false); onSelect({ kind: 'list', id: l.id }); }
              if (e.key === 'Escape') setAdding(false);
            }} onBlur={() => { if (!name.trim()) setAdding(false); }} />
        </div>
      )}
      <div style={{ flex: 1 }} />
      <div className="tiny muted" style={{ padding: '10px', lineHeight: 1.5 }}>{TAGLINE}</div>
    </aside>
  );
}

/** On phones the lists sidebar becomes a horizontal chip row. */
function MobileListPicker({ sel, onSelect }: { sel: ListSel; onSelect: (s: ListSel) => void }) {
  const lists = useDB(d => d.lists);
  return (
    <div className="mobile-lists">
      {SMART.map(s => (
        <button key={s.id} className={sel.kind === 'smart' && sel.id === s.id ? 'on' : ''} onClick={() => onSelect({ kind: 'smart', id: s.id })}>
          <s.icon size={14} color={sel.kind === 'smart' && sel.id === s.id ? 'white' : s.color} />{s.name}
        </button>
      ))}
      {lists.map(l => (
        <button key={l.id} className={sel.kind === 'list' && sel.id === l.id ? 'on' : ''} onClick={() => onSelect({ kind: 'list', id: l.id })}>
          <i style={{ width: 8, height: 8, borderRadius: 2, background: l.color }} />{l.locked && <Lock size={11} />}{l.name}
        </button>
      ))}
    </div>
  );
}

function Onboarding() {
  const [i, setI] = useState(0);
  const pages = [
    <>
      <KarmaAppIcon size={104} />
      <h1>Karma</h1>
      <div className="shloka">{SHLOKA}</div>
      <div className="meaning">{MEANING}</div>
      <div className="tag">{TAGLINE}</div>
    </>,
    <>
      <h1 style={{ fontSize: 26 }}>Everything in one calm place</h1>
      {[
        ['✅', 'Tasks with priorities', 'Inbox, Today, Upcoming, and lists. Type “tomorrow 9am !high”.'],
        ['🌱', 'Habits with goals', 'Daily, specific days or weekly. Streaks that respect rest days.'],
        ['⏱️', 'Focus timer', 'Pomodoro sessions that count toward your Karma.'],
        ['📈', 'Gentle statistics', 'Progress without pressure.'],
      ].map(([e, t, s]) => (
        <div className="feature" key={t}><span style={{ fontSize: 26 }}>{e}</span><div><b>{t}</b><small>{s}</small></div></div>
      ))}
    </>,
  ];
  return (
    <div className="onb" role="dialog" aria-label="Welcome to Karma">
      <button className="icon-btn" style={{ position: 'absolute', top: 16, right: 16, color: '#f5f1e8aa' }} aria-label="Skip" onClick={() => actions.setSettings({ onboarded: true })}><X size={18} /></button>
      <div className="onb-inner" key={i} style={{ animation: 'pop 0.4s var(--ease)' }}>
        {pages[i]}
        <div className="onb-dots">{pages.map((_, j) => <i key={j} className={i === j ? 'on' : ''} />)}</div>
        <button className="btn primary" onClick={() => { play('tap'); if (i < pages.length - 1) setI(i + 1); else { actions.setSettings({ onboarded: true }); play('success', true); } }}>
          {i < pages.length - 1 ? 'Continue' : 'Begin'}
        </button>
        {i === pages.length - 1 && cloudConfigured && (
          <button className="btn ghost onb-signin" onClick={() => { actions.setSettings({ onboarded: true }); openAuth('signin'); }}>
            I already have an account
          </button>
        )}
      </div>
    </div>
  );
}
