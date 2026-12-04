import { useMemo, useState } from 'react';
import { Area, AreaChart, Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { Flame, Crown, Zap, Sparkles } from 'lucide-react';
import { useDB } from '../lib/store';
import { byPriority, completionCurve, completionRate, focusCurve, habitCurve, heatmap, insight, karmaCurve, karmaTotal, totals, type Point, type Range } from '../lib/stats';
import { bestStreak, completedDays, perfectStreak, rate, streak } from '../lib/habits';
import { Ring, Segmented } from '../components/ui';

type Tab = 'overview' | 'tasks' | 'habits' | 'focus';

const tipStyle = { background: 'var(--bg)', border: '1px solid var(--hairline)', borderRadius: 10, fontSize: 12, boxShadow: 'var(--shadow)', color: 'var(--ink)' };
const axis = { stroke: 'var(--ink3)', fontSize: 11, tickLine: false, axisLine: false } as const;

function Curve({ data, color, unit = '' }: { data: Point[]; color: string; unit?: string }) {
  const id = 'g' + color.replace(/[^a-z0-9]/gi, '');
  const allSmall = data.every(d => d.value <= 4);
  return (
    <ResponsiveContainer width="100%" height={180}>
      <AreaChart data={data} margin={{ top: 8, right: 8, left: -18, bottom: 0 }}>
        <defs>
          <linearGradient id={id} x1="0" x2="0" y1="0" y2="1">
            <stop offset="0%" stopColor={color} stopOpacity={0.3} /><stop offset="100%" stopColor={color} stopOpacity={0.02} />
          </linearGradient>
        </defs>
        <CartesianGrid vertical={false} stroke="var(--hairline)" strokeDasharray="3 3" />
        <XAxis dataKey="label" {...axis} interval="preserveStartEnd" />
        <YAxis {...axis} domain={allSmall ? [0, 4] : [0, 'auto']} allowDecimals={false} width={44} tickCount={4} />
        <Tooltip contentStyle={tipStyle} cursor={{ stroke: 'var(--ink3)', strokeDasharray: '3 3' }} formatter={(v) => [`${v}${unit}`, '']} separator="" />
        <Area type="monotone" dataKey="value" stroke={color} strokeWidth={2} fill={`url(#${id})`} dot={{ r: 3, fill: color, strokeWidth: 0 }} activeDot={{ r: 5, stroke: 'var(--bg)', strokeWidth: 2 }} isAnimationActive />
      </AreaChart>
    </ResponsiveContainer>
  );
}

function Bars({ data, color, max, unit = '' }: { data: Point[]; color: string; max?: number; unit?: string }) {
  const top: number | 'auto' = max ?? (data.every(d => d.value <= 4) ? 4 : 'auto');
  return (
    <ResponsiveContainer width="100%" height={180}>
      <BarChart data={data} margin={{ top: 8, right: 8, left: -18, bottom: 0 }}>
        <CartesianGrid vertical={false} stroke="var(--hairline)" strokeDasharray="3 3" />
        <XAxis dataKey="label" {...axis} interval="preserveStartEnd" />
        <YAxis {...axis} domain={[0, top]} allowDecimals={false} width={44} tickCount={5} />
        <Tooltip contentStyle={tipStyle} cursor={{ fill: 'var(--fill)', radius: 6 }} formatter={(v) => [`${v}${unit}`, '']} separator="" />
        <Bar dataKey="value" fill={color} radius={[4, 4, 4, 4]} maxBarSize={14} background={{ fill: 'var(--dot)', radius: 4 }} />
      </BarChart>
    </ResponsiveContainer>
  );
}

function Card({ title, range, onRange, children, right }: { title: string; range?: Range; onRange?: (r: Range) => void; children: React.ReactNode; right?: React.ReactNode }) {
  return (
    <div className="card">
      <h3>
        <span className="grow truncate">{title}</span>
        {right}
        {range && onRange && <Segmented value={range} onChange={onRange} options={[{ value: 'day', label: 'D' }, { value: 'week', label: 'W' }, { value: 'month', label: 'M' }]} />}
      </h3>
      {children}
    </div>
  );
}

function useRange() { return useState<Range>('day'); }

export function StatsView({ embedded = false }: { embedded?: boolean }) {
  const db = useDB(d => d);
  const [tab, setTab] = useState<Tab>('overview');
  const t = useMemo(() => totals(db), [db]);
  return (
    <div className={embedded ? '' : 'page wide'}>
      <div className="page-head">
        {embedded ? <h2 style={{ margin: 0, fontSize: 18 }}>Statistics</h2> : <h1>Statistics</h1>}
        <div className="grow" />
        <Segmented value={tab} onChange={setTab} options={[{ value: 'overview', label: 'Overview' }, { value: 'tasks', label: 'Tasks' }, { value: 'habits', label: 'Habits' }, { value: 'focus', label: 'Focus' }]} />
      </div>
      {tab === 'overview' && <Overview t={t} />}
      {tab === 'tasks' && <TasksTab t={t} />}
      {tab === 'habits' && <HabitsTab />}
      {tab === 'focus' && <FocusTab t={t} />}
    </div>
  );
}

type T = ReturnType<typeof totals>;

function Overview({ t }: { t: T }) {
  const db = useDB(d => d);
  const [r1, s1] = useRange(); const [r2, s2] = useRange(); const [r3, s3] = useRange();
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div className="stats-row">
        <div className="stat"><div className="v">{t.completedToday}</div><div className="l">Tasks done today</div></div>
        <div className="stat"><div className="v">{t.habitsDoneToday}/{t.habitsToday}</div><div className="l">Habits today</div></div>
        <div className="stat"><div className="v">{t.focusToday}m</div><div className="l">Focus today</div></div>
        <div className="stat"><div className="v" style={{ color: 'var(--saffron-deep)' }}>{karmaTotal(db)}</div><div className="l">Karma earned</div></div>
      </div>
      <div className="grid2">
        <Card title="Karma" range={r1} onRange={s1}><Curve data={karmaCurve(db, r1)} color="#F97316" /><div className="tiny muted">Earned by doing: tasks, habits and focus. Never by results.</div></Card>
        <Card title="Tasks completed" range={r2} onRange={s2}><Curve data={completionCurve(db, r2)} color="#4772FA" /></Card>
        <Card title="Habit consistency" range={r3} onRange={s3}><Bars data={habitCurve(db, r3)} color="#22A35A" max={100} unit="%" /></Card>
        <Card title="Overall">
          <div className="stats-row" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
            <div className="stat" style={{ background: 'var(--bg)' }}><div className="v">{t.completed}</div><div className="l">Completed tasks</div></div>
            <div className="stat" style={{ background: 'var(--bg)' }}><div className="v">{t.pending}</div><div className="l">Pending tasks</div></div>
            <div className="stat" style={{ background: 'var(--bg)' }}><div className="v">{t.checkins}</div><div className="l">Habit check-ins</div></div>
            <div className="stat" style={{ background: 'var(--bg)' }}><div className="v">{t.pomosTotal}</div><div className="l">Pomodoros</div></div>
          </div>
        </Card>
      </div>
      <div className="card row" style={{ gap: 12 }}><Sparkles size={18} color="var(--saffron-deep)" /><span>{insight(db)}</span></div>
    </div>
  );
}

function TasksTab({ t }: { t: T }) {
  const db = useDB(d => d);
  const [r1, s1] = useRange(); const [r2, s2] = useRange();
  const pr = byPriority(db);
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div className="stats-row">
        <div className="stat"><div className="v">{t.tasks}</div><div className="l">All tasks</div></div>
        <div className="stat"><div className="v" style={{ color: 'var(--success)' }}>{t.completed}</div><div className="l">Completed</div></div>
        <div className="stat"><div className="v">{t.pending}</div><div className="l">Pending</div></div>
        <div className="stat"><div className="v" style={{ color: t.overdue ? 'var(--danger)' : undefined }}>{t.overdue}</div><div className="l">Overdue</div></div>
      </div>
      <div className="grid2">
        <Card title="Completion curve" range={r1} onRange={s1}><Curve data={completionCurve(db, r1)} color="#4772FA" /></Card>
        <Card title="Completion rate" range={r2} onRange={s2}><Bars data={completionRate(db, r2)} color="#4772FA" max={100} unit="%" /></Card>
      </div>
      <Card title="By priority">
        {pr.map(p => {
          const total = p.open + p.done;
          return (
            <div key={p.name} className="row" style={{ padding: '7px 0', gap: 12 }}>
              <span style={{ width: 70 }} className="tiny">{p.name}</span>
              <div className="progress-bar grow" style={{ ['--c' as string]: p.color, height: 8 }}><div style={{ width: `${total ? (p.done / total) * 100 : 0}%` }} /></div>
              <span className="tiny muted" style={{ width: 90, textAlign: 'right' }}>{p.done} done · {p.open} open</span>
            </div>
          );
        })}
      </Card>
    </div>
  );
}

function HabitsTab() {
  const db = useDB(d => d);
  const [r, s] = useRange();
  const live = db.habits.filter(h => !h.archived);
  const hm = heatmap(db, 16, db.settings.weekStartsOn);
  const avg = live.length ? live.reduce((a, h) => a + rate(h), 0) / live.length : 0;
  const longest = Math.max(0, ...live.map(bestStreak));
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div className="grid2">
        <Card title="Consistency (30 days)">
          <div className="row" style={{ gap: 20 }}>
            <div style={{ position: 'relative', width: 110, height: 110, display: 'grid', placeItems: 'center' }}>
              <div style={{ position: 'absolute', inset: 0 }}><Ring value={avg} size={110} stroke={10} color="var(--success)" /></div>
              <div style={{ textAlign: 'center' }}><div style={{ fontSize: 24, fontWeight: 700 }}>{Math.round(avg * 100)}%</div></div>
            </div>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }} className="tiny">
              <span className="row" style={{ gap: 6 }}><Flame size={14} color="var(--flame)" /> {perfectStreak(db.habits)} day all-habit streak</span>
              <span className="row" style={{ gap: 6 }}><Crown size={14} color="var(--saffron)" /> {longest} day longest streak</span>
              <span className="row" style={{ gap: 6 }}><Zap size={14} color="var(--accent)" /> {live.reduce((a, h) => a + completedDays(h), 0)} total check-ins</span>
            </div>
          </div>
        </Card>
        <Card title="Consistency curve" range={r} onRange={s}><Bars data={habitCurve(db, r)} color="#22A35A" max={100} unit="%" /></Card>
      </div>
      <Card title="Last 16 weeks">
        <div className="heat" role="img" aria-label="Habit completion heatmap">
          {hm.flat().map((v, i) => <i key={i} title={v === null ? '' : `${Math.round(v * 100)}%`} style={v ? { background: `color-mix(in srgb, var(--success) ${25 + v * 75}%, var(--dot))` } : undefined} />)}
        </div>
        <div className="row tiny muted" style={{ justifyContent: 'flex-end', marginTop: 8, gap: 4 }}>
          Less {[0, 0.33, 0.66, 1].map(v => <i key={v} style={{ width: 10, height: 10, borderRadius: 3, display: 'inline-block', background: v ? `color-mix(in srgb, var(--success) ${25 + v * 75}%, var(--dot))` : 'var(--dot)' }} />)} More
        </div>
      </Card>
      <Card title="Habits">
        {live.length === 0 && <div className="muted tiny">No habits yet.</div>}
        {live.map(h => (
          <div key={h.id} className="row" style={{ padding: '9px 0', gap: 12 }}>
            <div className="habit-icon" style={{ width: 34, height: 34, fontSize: 17, borderRadius: 10, background: `color-mix(in srgb, ${h.color} 16%, transparent)` }}>{h.icon}</div>
            <div className="grow">
              <div className="row"><b className="grow truncate" style={{ fontSize: 14 }}>{h.name}</b><span className="tiny muted">{Math.round(rate(h) * 100)}%</span></div>
              <div className="progress-bar" style={{ ['--c' as string]: h.color, margin: '5px 0 3px' }}><div style={{ width: `${rate(h) * 100}%` }} /></div>
              <div className="tiny muted row" style={{ gap: 10 }}><span><Flame size={11} /> {streak(h)} current</span><span><Crown size={11} /> {bestStreak(h)} best</span></div>
            </div>
          </div>
        ))}
      </Card>
    </div>
  );
}

function FocusTab({ t }: { t: T }) {
  const db = useDB(d => d);
  const [r, s] = useRange();
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
      <div className="stats-row">
        <div className="stat"><div className="v">{t.pomosToday}</div><div className="l">Today's pomos</div></div>
        <div className="stat"><div className="v">{t.focusToday}m</div><div className="l">Today's focus</div></div>
        <div className="stat"><div className="v">{t.pomosTotal}</div><div className="l">Total pomos</div></div>
        <div className="stat"><div className="v">{Math.floor(t.focusTotal / 60)}h {t.focusTotal % 60}m</div><div className="l">Total focus</div></div>
      </div>
      <Card title="Focus minutes" range={r} onRange={s}><Bars data={focusCurve(db, r)} color="#F2711C" unit=" min" /></Card>
    </div>
  );
}
