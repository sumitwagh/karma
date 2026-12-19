import { useEffect, useMemo, useRef, useState } from 'react';
import { Area, AreaChart, CartesianGrid, ReferenceLine, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { ArrowLeft, Calendar, Check, Crown, Flame, Flag, Hourglass, Images, Lock, MoreHorizontal, Pause, Pencil, Pin, Play, Plus, Quote, Sparkles, Target, Trash2, X } from 'lucide-react';
import type { Manifestation, ManifestCategory, ManifestNoteKind, ManifestTracking } from '../lib/types';
import { actions, newManifestation, useDB } from '../lib/store';
import { manifestActions } from '../lib/manifestActions';
import { CATEGORIES, PACE, TEMPLATES, TRACKING, activeDays, bestStreak, cat, cumulative, current, daysLeft, daysLeftText, didToday, elapsed, fmtNum, neededPerDay, pace, percent, progress, progressText, streak, target, type Pace } from '../lib/manifest';
import { addDays, dkey, parseKey, startOfWeek, today, uid } from '../lib/dates';
import { lock, unlock, useVault, resetVault } from '../lib/vault';
import { play } from '../lib/sound';
import { KarmaMark, Modal, Segmented } from '../components/ui';
import { Ring } from '../components/ManifestWidgets';
import { TAGLINE } from '../lib/brand';
import { GoalBanner, GoalPictures, VisionBoard } from './VisionBoard';

// ——— Gate ———

export function ManifestView({ selectedId, onSelect }: { selectedId: string | null; onSelect: (id: string | null) => void }) {
  const locked = useDB(d => d.settings.manifestLock);
  const vault = useVault();
  if (locked && vault.locked) return <div className="pane"><LockScreen /></div>;
  return <ManifestDashboard selectedId={selectedId} onSelect={onSelect} />;
}

function LockScreen() {
  const vault = useVault();
  const [pin, setPin] = useState('');
  const [busy, setBusy] = useState(false);
  const [shake, setShake] = useState(0);
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => { ref.current?.focus(); }, []);
  const submit = async (value = pin) => {
    if (value.length < 4 || busy) return;
    setBusy(true);
    const ok = await unlock(value);
    setBusy(false);
    if (!ok) { setShake(s => s + 1); setPin(''); play('uncheck'); } else play('success');
  };
  return (
    <div className="lock-screen">
      <div className="lock-icon"><Lock size={34} /></div>
      <h2>Manifest is private</h2>
      <p className="muted">Enter your PIN to see your goals and affirmations.</p>
      <div className="pin-dots" key={shake} style={shake ? { animation: 'shake 0.4s' } : undefined} aria-hidden>
        {Array.from({ length: Math.max(4, pin.length) }, (_, i) => <i key={i} className={i < pin.length ? 'on' : ''} />)}
      </div>
      <input ref={ref} className="pin-input" type="password" inputMode="numeric" autoComplete="off" aria-label="PIN" value={pin} maxLength={12}
        onChange={e => setPin(e.target.value.replace(/\D/g, ''))} onKeyDown={e => { if (e.key === 'Enter') void submit(); }} />
      <div className="pin-pad">
        {[1, 2, 3, 4, 5, 6, 7, 8, 9].map(n => <button key={n} onClick={() => setPin(p => (p + n).slice(0, 12))}>{n}</button>)}
        <button aria-label="Delete" onClick={() => setPin(p => p.slice(0, -1))}>⌫</button>
        <button onClick={() => setPin(p => (p + '0').slice(0, 12))}>0</button>
        <button className="go" aria-label="Unlock" disabled={pin.length < 4 || busy} onClick={() => void submit()}>{busy ? '…' : '→'}</button>
      </div>
      {vault.error && <div className="tiny" style={{ color: 'var(--danger)' }}>{vault.error}</div>}
      <button className="btn ghost sm muted" onClick={() => { if (confirm('Forgot your PIN? Your encrypted manifestations cannot be recovered and will be deleted from this browser. Continue?')) resetVault(); }}>Forgot PIN</button>
      <div className="tiny muted" style={{ marginTop: 'auto' }}>{TAGLINE}</div>
    </div>
  );
}

// ——— Dashboard ———

type Filter = 'active' | 'done' | 'all';

function ManifestDashboard({ selectedId, onSelect }: { selectedId: string | null; onSelect: (id: string | null) => void }) {
  const all = useDB(d => d.manifestations);
  const lockOn = useDB(d => d.settings.manifestLock);
  const [filter, setFilter] = useState<Filter>('active');
  const [tab, setTabState] = useState<'goals' | 'board'>(() => (localStorage.getItem('karma.manifest.tab') === 'board' ? 'board' : 'goals'));
  const setTab = (t: 'goals' | 'board') => { setTabState(t); localStorage.setItem('karma.manifest.tab', t); play('tap'); };
  const pictures = useDB(d => d.images.length);
  const [editing, setEditing] = useState<Manifestation | null>(null);
  const [logging, setLogging] = useState<Manifestation | null>(null);
  const selected = all.find(m => m.id === selectedId) ?? null;

  const shown = useMemo(() => {
    const list = filter === 'active' ? all.filter(m => m.status !== 'completed') : filter === 'done' ? all.filter(m => m.status === 'completed') : all;
    return [...list].sort((a, b) => Number(a.status === 'paused') - Number(b.status === 'paused') || (a.deadline ?? '9999').localeCompare(b.deadline ?? '9999') || a.order - b.order);
  }, [all, filter]);

  const intention = useMemo(() => {
    const act = all.filter(m => m.status === 'inProgress' && m.affirmation);
    if (!act.length) return null;
    const day = Math.floor(today().getTime() / 86_400_000);
    return [...act].sort((a, b) => a.createdAt.localeCompare(b.createdAt))[day % act.length];
  }, [all]);

  const active = all.filter(m => m.status !== 'completed');
  const avg = active.length ? active.reduce((a, m) => a + progress(m), 0) / active.length : 0;
  const best = Math.max(0, ...all.map(streak));

  const quick = (m: Manifestation) => {
    if (m.tracking === 'days') manifestActions.toggleDay(m.id);
    else setLogging(m);
  };

  return (
    <div className="main">
      <div className="pane">
        <div className="page wide">
          <div className="page-head">
            <div className="grow" style={{ minWidth: 0 }}>
              <h1>Manifest</h1>
              <div className="muted" style={{ fontSize: 14, marginTop: 2 }}>Name it. Act on it daily. Let go of the rest.</div>
            </div>
            {lockOn && <button className="icon-btn" style={{ background: 'var(--fill)' }} title="Lock now" aria-label="Lock Manifest" onClick={() => { onSelect(null); lock(); }}><Lock size={16} /></button>}
            {tab === 'goals' && <button className="btn primary sm" onClick={() => setEditing(newManifestation())}><Plus size={15} /> New</button>}
          </div>

          <div className="m-tabs" role="tablist" aria-label="Manifest">
            <button role="tab" aria-selected={tab === 'goals'} className={tab === 'goals' ? 'on' : ''} onClick={() => setTab('goals')}><Target size={15} /> Goals <span className="n">{all.length}</span></button>
            <button role="tab" aria-selected={tab === 'board'} className={tab === 'board' ? 'on' : ''} onClick={() => setTab('board')}><Images size={15} /> Vision board <span className="n">{pictures}</span></button>
          </div>

          {tab === 'board' ? <VisionBoard /> : all.length === 0 ? (
            <div className="empty" style={{ paddingTop: 40 }}>
              <div className="glyph" style={{ background: 'color-mix(in srgb, var(--saffron) 14%, transparent)', width: 96, height: 96 }}><KarmaMark size={46} ring="var(--ink)" /></div>
              <h3 style={{ fontSize: 18 }}>What do you want to bring into your life?</h3>
              <div style={{ maxWidth: 420, margin: '0 auto' }}>Write it down, give it a deadline, and take one small step at a time. Karma keeps track so you can keep acting.</div>
              <div style={{ marginTop: 18 }}><button className="btn primary" onClick={() => setEditing(newManifestation())}><Sparkles size={16} /> Create a manifestation</button></div>
              <div className="tiny muted" style={{ marginTop: 22, display: 'grid', gap: 6 }}>{TEMPLATES.slice(0, 3).map(t => <span key={t.id}>{cat(t.category).emoji} {t.example}</span>)}</div>
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
              {intention && (
                <div className="intention" style={{ ['--c' as string]: cat(intention.category).color }}>
                  <Quote size={18} />
                  <div>
                    <div className="aff">{intention.affirmation}</div>
                    <div className="tiny muted">Today's intention · {intention.title}</div>
                  </div>
                </div>
              )}
              <div className="stats-row">
                <div className="stat"><div className="v">{active.length}</div><div className="l">Active</div></div>
                <div className="stat"><div className="v">{Math.round(avg * 100)}%</div><div className="l">Avg. progress</div></div>
                <div className="stat"><div className="v" style={{ color: 'var(--flame)' }}>{best}</div><div className="l">Best streak</div></div>
                <div className="stat"><div className="v" style={{ color: 'var(--success)' }}>{all.length - active.length}</div><div className="l">Achieved</div></div>
              </div>
              <Segmented value={filter} onChange={setFilter} options={[{ value: 'active', label: 'Active' }, { value: 'done', label: 'Achieved' }, { value: 'all', label: 'All' }]} />
              {shown.length === 0 ? (
                <div className="muted" style={{ textAlign: 'center', padding: 40 }}>{filter === 'done' ? 'Achieved goals will rest here.' : 'Nothing active. Start something small.'}</div>
              ) : (
                <div className="m-grid">
                  {shown.map((m, i) => <ManifestCard key={m.id} m={m} index={i} selected={m.id === selectedId} onOpen={() => onSelect(m.id)} onQuick={() => quick(m)} />)}
                </div>
              )}
            </div>
          )}
        </div>
      </div>
      {selected && <ManifestDetail m={selected} onClose={() => onSelect(null)} onEdit={() => setEditing(selected)} onLog={() => setLogging(selected)} />}
      {editing && <ManifestEditor m={editing} onClose={() => setEditing(null)} onCreated={id => onSelect(id)} />}
      {logging && <LogModal m={logging} onClose={() => setLogging(null)} />}
    </div>
  );
}

function PacePill({ p }: { p: Pace }) {
  const { label, tone } = PACE[p];
  const color = tone === 'good' ? 'var(--success)' : tone === 'warn' ? 'var(--warning)' : tone === 'bad' ? 'var(--danger)' : 'var(--ink2)';
  return <span className="pill" style={{ color, background: `color-mix(in srgb, ${color} 12%, transparent)` }}>{label}</span>;
}

function ManifestCard({ m, selected, onOpen, onQuick, index }: { m: Manifestation; selected: boolean; onOpen: () => void; onQuick: () => void; index: number }) {
  const c = cat(m.category);
  const left = daysLeft(m);
  const st = streak(m);
  const done = m.tracking === 'days' && didToday(m);
  return (
    <div className={`m-card ${selected ? 'selected' : ''} ${m.status === 'paused' ? 'paused' : ''}`} style={{ animationDelay: `${index * 40}ms`, ['--c' as string]: c.color }}
      onClick={onOpen} role="button" tabIndex={0} onKeyDown={e => { if (e.key === 'Enter') onOpen(); }}>
      <GoalBanner goalId={m.id} />
      <div className="row">
        <span className="pill" style={{ color: c.color, background: `color-mix(in srgb, ${c.color} 12%, transparent)` }}>{c.emoji} {c.name}</span>
        <div className="grow" />
        {m.pinned && <Pin size={13} className="muted" aria-label="Shown on Today" />}
        <PacePill p={pace(m)} />
      </div>
      <div className="m-title">{m.title}</div>
      <div className="row" style={{ gap: 16 }}>
        <Ring value={progress(m)} size={64} stroke={7} color={c.color}><b style={{ fontSize: 15 }}>{percent(m)}%</b></Ring>
        <div className="grow" style={{ minWidth: 0 }}>
          <div style={{ fontWeight: 600, fontSize: 14 }} className="truncate">{progressText(m)}</div>
          <div className="row tiny muted" style={{ gap: 12, marginTop: 6 }}>
            {left !== null && m.status !== 'completed' && <span className="row" style={{ gap: 4, color: left < 0 ? 'var(--danger)' : undefined }}><Calendar size={12} /> {daysLeftText(left)}</span>}
            <span className="row" style={{ gap: 4, color: st > 0 ? 'var(--flame)' : undefined }}><Flame size={12} /> {st}</span>
          </div>
        </div>
        {m.status !== 'completed' && (
          <button className={`m-quick ${done ? 'on' : ''}`} aria-label={m.tracking === 'days' ? (done ? 'Undo today' : 'Check in today') : 'Log progress'}
            onClick={e => { e.stopPropagation(); onQuick(); }}>
            {done ? <Check size={18} strokeWidth={3} /> : <Plus size={18} strokeWidth={2.6} />}
          </button>
        )}
      </div>
      {m.affirmation && <div className="m-aff truncate">{m.affirmation}</div>}
    </div>
  );
}

// ——— Detail ———

function ManifestDetail({ m, onClose, onEdit, onLog }: { m: Manifestation; onClose: () => void; onEdit: () => void; onLog: () => void }) {
  const c = cat(m.category);
  const [newMs, setNewMs] = useState('');
  const [noteKind, setNoteKind] = useState<ManifestNoteKind | null>(null);
  const [menu, setMenu] = useState(false);
  const left = daysLeft(m);
  const el = elapsed(m);
  const need = neededPerDay(m);
  const pts = cumulative(m);
  const act = activeDays(m);
  const weekStartsOn = useDB(d => d.settings.weekStartsOn);
  const heatStart = addDays(startOfWeek(today(), weekStartsOn), -14 * 7);

  const addMilestone = () => {
    const t = newMs.trim(); if (!t) return;
    actions.patchManifest(m.id, x => ({ ...x, milestones: [...x.milestones, { id: uid(), title: t, done: false, doneAt: null }] }));
    setNewMs(''); play('tap');
  };

  return (
    <aside className="detail-pane m-detail" aria-label={`${m.title} details`} style={{ ['--c' as string]: c.color }}>
      <div className="detail-top">
        <button className="icon-btn" aria-label="Back" onClick={onClose}><ArrowLeft size={18} /></button>
        <div className="grow truncate" style={{ fontWeight: 600 }}>{m.title}</div>
        <button className="icon-btn" aria-label="Edit" onClick={onEdit}><Pencil size={16} /></button>
        <div className="popover-wrap">
          <button className="icon-btn" aria-label="More" onClick={() => setMenu(o => !o)}><MoreHorizontal size={18} /></button>
          {menu && (
            <div className="popover menu" onClick={() => setMenu(false)}>
              <button onClick={() => actions.patchManifest(m.id, x => ({ ...x, pinned: !x.pinned }))}><Pin size={14} /> {m.pinned ? 'Remove from Today' : 'Show on Today'}</button>
              {m.status === 'paused' ? <button onClick={() => manifestActions.setStatus(m.id, 'inProgress')}><Play size={14} /> Resume</button>
                : m.status === 'completed' ? <button onClick={() => manifestActions.setStatus(m.id, 'inProgress')}><Play size={14} /> Reopen</button>
                : <>
                  <button onClick={() => manifestActions.setStatus(m.id, 'paused')}><Pause size={14} /> Pause</button>
                  <button onClick={() => manifestActions.setStatus(m.id, 'completed')}><Check size={14} /> Mark achieved</button>
                </>}
              <button className="danger" onClick={() => { if (confirm(`Delete “${m.title}”?`)) { actions.deleteManifest(m.id); onClose(); } }}><Trash2 size={14} /> Delete</button>
            </div>
          )}
        </div>
      </div>
      <div className="detail-body" style={{ gap: 14 }}>
        <div className="card">
          <div className="row" style={{ flexWrap: 'wrap' }}>
            <span className="pill" style={{ color: c.color, background: `color-mix(in srgb, ${c.color} 12%, transparent)` }}>{c.emoji} {c.name}</span>
            <span className="pill">{({ notStarted: 'Not started', inProgress: 'In progress', completed: 'Completed', paused: 'Paused' })[m.status]}</span>
            <div className="grow" /><PacePill p={pace(m)} />
          </div>
          {m.details && <p className="muted" style={{ fontSize: 14, margin: '10px 0 0' }}>{m.details}</p>}
          <div className="row" style={{ gap: 18, marginTop: 14 }}>
            <Ring value={progress(m)} size={116} stroke={11} color={c.color}>
              <div><div style={{ fontSize: 26, fontWeight: 800 }}>{percent(m)}%</div><div className="tiny muted">complete</div></div>
            </Ring>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 6, minWidth: 0 }}>
              <b>{progressText(m)}</b>
              {m.deadline && <span className="tiny muted row" style={{ gap: 4 }}><Flag size={12} /> {parseKey(m.deadline).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}</span>}
              {need !== null && m.status === 'inProgress' && <span className="tiny muted">About {fmtNum(Math.round(need * 10) / 10)} {m.tracking === 'days' ? 'check-in' : m.unit} a day to finish on time</span>}
              {m.status !== 'completed' && <QuickAction m={m} onLog={onLog} />}
            </div>
          </div>
        </div>

        <GoalPictures goalId={m.id} color={c.color} />

        <div className="stats-row" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
          <div className="stat"><div className="v" style={{ color: 'var(--flame)' }}><Flame size={16} /> {streak(m)}</div><div className="l">Current streak</div></div>
          <div className="stat"><div className="v"><Crown size={16} color="var(--saffron)" /> {bestStreak(m)}</div><div className="l">Best streak</div></div>
          <div className="stat"><div className="v">{act.size}</div><div className="l">Active days</div></div>
          <div className="stat"><div className="v"><Hourglass size={15} /> {left === null ? '∞' : left >= 0 ? left : '–'}</div><div className="l">{left === null ? 'No deadline' : left >= 0 ? 'Days left' : 'Past deadline'}</div></div>
        </div>

        <div className="card">
          <h3>Completion timeline</h3>
          {el !== null ? (
            <>
              <Bar label="Time passed" value={el} color="var(--ink3)" />
              <Bar label="Progress" value={progress(m)} color={c.color} />
              <div className="row tiny muted" style={{ justifyContent: 'space-between', marginTop: 6 }}>
                <span>{parseKey(m.startDate).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</span><span>Today</span>
                <span>{parseKey(m.deadline!).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</span>
              </div>
            </>
          ) : <div className="tiny muted">No deadline yet. Add one when you're ready to commit to a date.</div>}
        </div>

        <div className="card">
          <h3>{m.tracking === 'milestones' ? 'Milestones' : 'Smaller achievements'} {m.milestones.length > 0 && <span className="muted tiny" style={{ marginLeft: 'auto' }}>{m.milestones.filter(x => x.done).length}/{m.milestones.length}</span>}</h3>
          {m.milestones.map(ms => (
            <div key={ms.id} className={`task-row ${ms.done ? 'done' : ''}`} style={{ padding: '7px 2px' }}>
              <button className={`check round ${ms.done ? 'on' : ''}`} style={{ ['--c' as string]: c.color }} aria-label={ms.done ? `Undo ${ms.title}` : `Complete ${ms.title}`}
                onClick={() => manifestActions.toggleMilestone(m.id, ms.id)}>
                <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="white" strokeWidth="3.5" strokeLinecap="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
              </button>
              <span className="title">{ms.title}</span>
              {ms.doneAt && <span className="meta">{new Date(ms.doneAt).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</span>}
              <button className="icon-btn" style={{ width: 26, height: 26 }} aria-label="Remove" onClick={() => actions.patchManifest(m.id, x => ({ ...x, milestones: x.milestones.filter(y => y.id !== ms.id) }))}><X size={13} /></button>
            </div>
          ))}
          <div className="checklist-item">
            <Plus size={16} color={c.color} style={{ margin: '0 2px' }} />
            <input value={newMs} placeholder={m.tracking === 'milestones' ? 'Add a step, e.g. Book 1: Atomic Habits' : 'Add a smaller achievement'} onChange={e => setNewMs(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') addMilestone(); }} />
          </div>
        </div>

        <div className="card">
          <h3>Progress history</h3>
          {pts.length < 2 ? <div className="tiny muted">Your progress line appears after the first log.</div> : (
            <ResponsiveContainer width="100%" height={170}>
              <AreaChart data={pts} margin={{ top: 10, right: 8, left: -20, bottom: 0 }}>
                <defs><linearGradient id="mg" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor={c.color} stopOpacity={0.3} /><stop offset="1" stopColor={c.color} stopOpacity={0.02} /></linearGradient></defs>
                <CartesianGrid vertical={false} stroke="var(--hairline)" strokeDasharray="3 3" />
                <XAxis dataKey="label" stroke="var(--ink3)" fontSize={11} tickLine={false} axisLine={false} interval="preserveStartEnd" />
                <YAxis stroke="var(--ink3)" fontSize={11} tickLine={false} axisLine={false} width={44} domain={[0, Math.max(target(m), ...pts.map(p => p.value))]} />
                <Tooltip contentStyle={{ background: 'var(--bg)', border: '1px solid var(--hairline)', borderRadius: 10, fontSize: 12 }} />
                <ReferenceLine y={target(m)} stroke="var(--ink3)" strokeDasharray="4 4" label={{ value: 'Target', position: 'insideTopRight', fontSize: 11, fill: 'var(--ink2)' }} />
                <Area type="monotone" dataKey="value" stroke={c.color} strokeWidth={2} fill="url(#mg)" dot={{ r: 3, fill: c.color, strokeWidth: 0 }} />
              </AreaChart>
            </ResponsiveContainer>
          )}
        </div>

        <div className="card">
          <h3>Daily activity <span className="muted tiny" style={{ marginLeft: 'auto' }}>{act.size} days</span></h3>
          <div className="heat">
            {Array.from({ length: 15 * 7 }, (_, i) => {
              const d = addDays(heatStart, Math.floor(i / 7) * 7 + (i % 7));
              const k = dkey(d);
              return <i key={k} title={d.toDateString()} style={d > today() ? { background: 'transparent' } : act.has(k) ? { background: c.color } : undefined} />;
            })}
          </div>
          <div className="tiny muted" style={{ marginTop: 8 }}>Each square is a day you moved it forward. {streak(m)} in a row right now.</div>
        </div>

        <div className="card">
          <h3>Notes & affirmations</h3>
          {m.affirmation && <div className="intention" style={{ marginBottom: 10 }}><Quote size={16} /><div className="aff">{m.affirmation}</div></div>}
          {[...m.notes].sort((a, b) => b.createdAt.localeCompare(a.createdAt)).map(n => (
            <div key={n.id} className="row" style={{ alignItems: 'flex-start', padding: '8px 0', gap: 10 }}>
              <span style={{ color: c.color }}>{n.kind === 'affirmation' ? '❝' : n.kind === 'reason' ? '♡' : '✎'}</span>
              <div className="grow"><div style={{ fontSize: 14 }}>{n.text}</div><div className="tiny muted">{({ affirmation: 'Affirmation', reason: 'Why it matters', reflection: 'Reflection' })[n.kind]} · {new Date(n.createdAt).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</div></div>
              <button className="icon-btn" style={{ width: 26, height: 26 }} aria-label="Delete note" onClick={() => actions.patchManifest(m.id, x => ({ ...x, notes: x.notes.filter(y => y.id !== n.id) }))}><X size={13} /></button>
            </div>
          ))}
          <div className="chips" style={{ marginTop: 8 }}>
            <button onClick={() => setNoteKind('affirmation')}>+ Affirmation</button>
            <button onClick={() => setNoteKind('reason')}>+ Why</button>
            <button onClick={() => setNoteKind('reflection')}>+ Reflection</button>
          </div>
        </div>

        <div className="card">
          <h3>Progress log <span className="muted tiny" style={{ marginLeft: 'auto' }}>{m.logs.length}</span></h3>
          {m.logs.length === 0 && <div className="tiny muted">Every step you log shows up here.</div>}
          {[...m.logs].sort((a, b) => b.date.localeCompare(a.date)).slice(0, 30).map(l => (
            <div key={l.id} className="row" style={{ padding: '6px 0', fontSize: 14 }}>
              <span className="tiny muted" style={{ width: 60 }}>{new Date(l.date).toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</span>
              <b>{m.tracking === 'days' ? 'Checked in' : `${l.amount >= 0 ? '+' : ''}${fmtNum(l.amount)} ${m.unit}`}</b>
              <span className="muted tiny truncate grow">{l.note}</span>
              <button className="icon-btn" style={{ width: 26, height: 26 }} aria-label="Delete entry" onClick={() => actions.patchManifest(m.id, x => ({ ...x, logs: x.logs.filter(y => y.id !== l.id) }))}><Trash2 size={13} /></button>
            </div>
          ))}
        </div>
      </div>
      {noteKind && <NoteModal kind={noteKind} onClose={() => setNoteKind(null)} onSave={text => {
        actions.patchManifest(m.id, x => ({ ...x, notes: [...x.notes, { id: uid(), text, kind: noteKind, createdAt: new Date().toISOString() }], affirmation: noteKind === 'affirmation' && !x.affirmation ? text : x.affirmation }));
        setNoteKind(null);
      }} />}
    </aside>
  );
}

function QuickAction({ m, onLog }: { m: Manifestation; onLog: () => void }) {
  const c = cat(m.category).color;
  if (m.tracking === 'days') {
    const done = didToday(m);
    return <button className="btn sm" style={{ background: done ? 'var(--success)' : c, color: 'white', alignSelf: 'flex-start' }} onClick={() => manifestActions.toggleDay(m.id)}>{done ? <><Check size={14} /> Done today</> : 'Check in today'}</button>;
  }
  if (m.tracking === 'milestones') {
    const next = m.milestones.find(x => !x.done);
    return next ? <button className="btn sm truncate" style={{ background: c, color: 'white', alignSelf: 'flex-start', maxWidth: 220 }} onClick={() => manifestActions.toggleMilestone(m.id, next.id)}><Check size={14} /> Done: {next.title}</button> : null;
  }
  return <button className="btn sm" style={{ background: c, color: 'white', alignSelf: 'flex-start' }} onClick={onLog}><Plus size={14} /> Log progress</button>;
}

function Bar({ label, value, color }: { label: string; value: number; color: string }) {
  return (
    <div style={{ marginBottom: 10 }}>
      <div className="row tiny" style={{ justifyContent: 'space-between', marginBottom: 4 }}><span>{label}</span><span className="muted">{Math.round(value * 100)}%</span></div>
      <div className="progress-bar" style={{ ['--c' as string]: color, height: 8 }}><div style={{ width: `${Math.max(2, value * 100)}%` }} /></div>
    </div>
  );
}

function NoteModal({ kind, onClose, onSave }: { kind: ManifestNoteKind; onClose: () => void; onSave: (t: string) => void }) {
  const [text, setText] = useState('');
  const prompt = { affirmation: 'Write it in the present tense, as if it’s already true.', reason: 'Why does this matter to you? Future-you will read this on a hard day.', reflection: 'What did you notice? What helped, what got in the way?' }[kind];
  return (
    <Modal title={{ affirmation: 'Affirmation', reason: 'Why it matters', reflection: 'Reflection' }[kind]} onClose={onClose}
      action={<button className="btn primary sm" disabled={!text.trim()} style={{ opacity: text.trim() ? 1 : 0.4 }} onClick={() => onSave(text.trim())}>Save</button>}>
      <p className="muted" style={{ fontSize: 14 }}>{prompt}</p>
      <textarea className="field" autoFocus value={text} onChange={e => setText(e.target.value)} />
    </Modal>
  );
}

// ——— Log progress ———

function LogModal({ m, onClose }: { m: Manifestation; onClose: () => void }) {
  const t = target(m);
  const quicks = t < 20 ? [1, 2, 5] : t < 200 ? [1, 5, 10] : t < 5000 ? [50, 100, 500] : [1000, 5000, 10000];
  const [amount, setAmount] = useState(String(quicks[0]));
  const [asTotal, setAsTotal] = useState(false);
  const [note, setNote] = useState('');
  const [date, setDate] = useState(dkey(today()));
  const live = useDB(d => d.manifestations.find(x => x.id === m.id)) ?? m;
  if (m.tracking === 'milestones') {
    return (
      <Modal title={m.title} onClose={onClose}>
        <span className="label">Tick off a step</span>
        {live.milestones.map(ms => (
          <button key={ms.id} className={`task-row ${ms.done ? 'done' : ''}`} style={{ width: '100%', textAlign: 'left' }} onClick={() => manifestActions.toggleMilestone(m.id, ms.id)}>
            <span className={`check round ${ms.done ? 'on' : ''}`} style={{ ['--c' as string]: cat(m.category).color }}><svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="white" strokeWidth="3.5" strokeLinecap="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg></span>
            <span className="title">{ms.title}</span>
          </button>
        ))}
        {live.milestones.length === 0 && <div className="muted tiny">Add steps from the goal's page.</div>}
      </Modal>
    );
  }
  const submit = () => {
    const n = Number(amount);
    if (!Number.isFinite(n)) return;
    const delta = asTotal ? n - current(live) : n;
    if (delta !== 0) {
      const d = parseKey(date); const now = new Date(); d.setHours(now.getHours(), now.getMinutes());
      manifestActions.log(m.id, delta, note.trim(), d);
    }
    onClose();
  };
  return (
    <Modal title="Log progress" onClose={onClose} action={<button className="btn primary sm" onClick={submit}>Log</button>}>
      <div className="muted tiny" style={{ marginTop: 12 }}>{m.title} · currently {progressText(live)}</div>
      <span className="label">Mode</span>
      <Segmented value={asTotal ? 'total' : 'add'} onChange={v => setAsTotal(v === 'total')} options={[{ value: 'add', label: 'Add' }, { value: 'total', label: 'Set total' }]} />
      <span className="label">{asTotal ? 'New total' : 'Amount'} {m.unit && `(${m.unit})`}</span>
      <div className="row">
        <input className="field" autoFocus type="number" inputMode="decimal" value={amount} onChange={e => setAmount(e.target.value)} onKeyDown={e => { if (e.key === 'Enter') submit(); }} />
        {!asTotal && quicks.map(q => <button key={q} className="btn sm" onClick={() => setAmount(String(q))}>+{fmtNum(q)}</button>)}
      </div>
      <span className="label">Date</span>
      <input type="date" className="field" value={date} max={dkey(today())} onChange={e => e.target.value && setDate(e.target.value)} />
      <span className="label">Note</span>
      <input className="field" value={note} placeholder="Optional" onChange={e => setNote(e.target.value)} />
    </Modal>
  );
}

// ——— Editor ———

function ManifestEditor({ m, onClose, onCreated }: { m: Manifestation; onClose: () => void; onCreated: (id: string) => void }) {
  const exists = useDB(d => d.manifestations.some(x => x.id === m.id));
  const [x, setX] = useState<Manifestation>(m);
  const [why, setWhy] = useState('');
  const [hasDeadline, setHasDeadline] = useState(m.deadline !== null);
  const [newMs, setNewMs] = useState('');
  const [tpl, setTpl] = useState<string | null>(null);
  const set = (p: Partial<Manifestation>) => setX(v => ({ ...v, ...p }));
  const ok = x.title.trim() && (x.tracking !== 'milestones' || x.milestones.length > 0) && (x.tracking === 'milestones' || x.target > 0);
  const save = () => {
    if (!ok) return;
    let out: Manifestation = { ...x, title: x.title.trim(), deadline: hasDeadline ? x.deadline ?? dkey(addDays(parseKey(x.startDate), 30)) : null, unit: x.tracking === 'days' ? 'days' : x.unit };
    if (!exists) {
      out = { ...out, status: parseKey(out.startDate) <= today() ? 'inProgress' : 'notStarted',
        notes: [...(why.trim() ? [{ id: uid(), text: why.trim(), kind: 'reason' as const, createdAt: new Date().toISOString() }] : []),
          ...(out.affirmation.trim() ? [{ id: uid(), text: out.affirmation.trim(), kind: 'affirmation' as const, createdAt: new Date().toISOString() }] : [])] };
    }
    actions.saveManifest(out);
    play(exists ? 'tap' : 'success');
    onClose();
    if (!exists) onCreated(out.id);
  };
  const apply = (id: string) => {
    const t = TEMPLATES.find(y => y.id === id)!;
    setTpl(id); play('tap');
    set({ title: t.title, category: t.category, tracking: t.tracking, target: t.target, unit: t.unit, affirmation: t.affirmation,
      deadline: dkey(addDays(parseKey(x.startDate), t.days)), milestones: (t.milestones ?? []).map(title => ({ id: uid(), title, done: false, doneAt: null })) });
    setHasDeadline(true);
  };
  return (
    <Modal title={exists ? 'Edit Manifestation' : 'New Manifestation'} onClose={onClose}
      action={<button className="btn primary sm" disabled={!ok} style={{ opacity: ok ? 1 : 0.4 }} onClick={save}>{exists ? 'Save' : 'Create'}</button>}>
      {!exists && (
        <>
          <span className="label">Start from an idea</span>
          <div className="chips">{TEMPLATES.map(t => <button key={t.id} className={tpl === t.id ? 'on' : ''} onClick={() => apply(t.id)}>{cat(t.category).emoji} {t.example}</button>)}</div>
        </>
      )}
      <span className="label">Goal</span>
      <input className="field" style={{ height: 44, fontSize: 16 }} autoFocus value={x.title} placeholder="What do you want to achieve?" onChange={e => set({ title: e.target.value })} />
      <span className="label">Description</span>
      <textarea className="field" value={x.details} placeholder="Describe it in detail (optional)" onChange={e => set({ details: e.target.value })} />
      <span className="label">Category</span>
      <div className="cat-grid">
        {CATEGORIES.map(c => (
          <button key={c.id} className={x.category === c.id ? 'on' : ''} style={{ ['--c' as string]: c.color }} onClick={() => set({ category: c.id as ManifestCategory })}>
            <span style={{ fontSize: 18 }}>{c.emoji}</span>{c.name}
          </button>
        ))}
      </div>
      <span className="label">Track by</span>
      <Segmented value={x.tracking} onChange={v => set({ tracking: v as ManifestTracking })} options={TRACKING.map(t => ({ value: t.id, label: t.name }))} />
      <div className="tiny muted" style={{ marginTop: 6 }}>{TRACKING.find(t => t.id === x.tracking)!.help}</div>
      {x.tracking === 'amount' && (
        <div className="row" style={{ gap: 10, marginTop: 10 }}>
          <div className="grow"><span className="label">Target</span><input className="field" type="number" inputMode="decimal" value={x.target} onChange={e => set({ target: Number(e.target.value) })} /></div>
          <div style={{ width: 110 }}><span className="label">Unit</span><input className="field" value={x.unit} placeholder="kg, ₹, pages" onChange={e => set({ unit: e.target.value })} /></div>
          <div style={{ width: 120 }}><span className="label">Already done</span><input className="field" type="number" inputMode="decimal" value={x.baseline} onChange={e => set({ baseline: Number(e.target.value) })} /></div>
        </div>
      )}
      {x.tracking === 'days' && (
        <div className="row" style={{ marginTop: 10 }}><span className="grow">Target days</span><input className="field" style={{ width: 100 }} type="number" min={1} value={x.target} onChange={e => set({ target: Math.max(1, Number(e.target.value)) })} /></div>
      )}
      {x.tracking === 'milestones' && (
        <div style={{ marginTop: 10 }}>
          {x.milestones.map((ms, i) => (
            <div key={ms.id} className="checklist-item"><span className="muted tiny" style={{ width: 18 }}>{i + 1}.</span>
              <input value={ms.title} onChange={e => set({ milestones: x.milestones.map(y => y.id === ms.id ? { ...y, title: e.target.value } : y) })} />
              <button className="icon-btn" style={{ width: 26, height: 26 }} aria-label="Remove step" onClick={() => set({ milestones: x.milestones.filter(y => y.id !== ms.id) })}><X size={13} /></button>
            </div>
          ))}
          <div className="checklist-item"><Plus size={16} color="var(--accent)" />
            <input value={newMs} placeholder="Add a step" onChange={e => setNewMs(e.target.value)}
              onKeyDown={e => { if (e.key === 'Enter' && newMs.trim()) { set({ milestones: [...x.milestones, { id: uid(), title: newMs.trim(), done: false, doneAt: null }] }); setNewMs(''); } }} />
          </div>
        </div>
      )}
      <div className="row" style={{ gap: 12 }}>
        <div className="grow"><span className="label">Start</span><input type="date" className="field" value={x.startDate} onChange={e => e.target.value && set({ startDate: e.target.value })} /></div>
        <div className="grow"><span className="label">Deadline</span>
          <input type="date" className="field" disabled={!hasDeadline} value={hasDeadline ? x.deadline ?? '' : ''} min={x.startDate} onChange={e => set({ deadline: e.target.value || null })} />
        </div>
      </div>
      <div className="chips" style={{ marginTop: 8 }}>
        {[30, 45, 60, 90, 180, 365].map(n => <button key={n} onClick={() => { setHasDeadline(true); set({ deadline: dkey(addDays(parseKey(x.startDate), n)) }); }}>{n >= 180 ? `${n / 30} months` : `${n} days`}</button>)}
        <button className={!hasDeadline ? 'on' : ''} onClick={() => setHasDeadline(h => !h)}>No deadline</button>
      </div>
      <span className="label">Affirmation</span>
      <input className="field" value={x.affirmation} placeholder="I am… (present tense)" onChange={e => set({ affirmation: e.target.value })} />
      {!exists && <><span className="label">Why it matters</span><input className="field" value={why} placeholder="Future-you will read this on a hard day" onChange={e => setWhy(e.target.value)} /></>}
    </Modal>
  );
}

