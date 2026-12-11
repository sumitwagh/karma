import type { ReactNode } from 'react';
import { Area, AreaChart, Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { AlertTriangle, Loader2 } from 'lucide-react';

export function Card({ title, action, children, className = '' }: { title?: string; action?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={`card ${className}`}>
      {(title || action) && <header className="card-head">{title && <h2>{title}</h2>}{action}</header>}
      {children}
    </section>
  );
}

export function Stat({ label, value, sub, tone }: { label: string; value: ReactNode; sub?: ReactNode; tone?: 'good' | 'warn' | 'bad' }) {
  return (
    <div className="stat">
      <div className="stat-label">{label}</div>
      <div className={`stat-value ${tone ?? ''}`}>{value}</div>
      {sub && <div className="stat-sub">{sub}</div>}
    </div>
  );
}

export function Badge({ children, tone = 'neutral' }: { children: ReactNode; tone?: 'neutral' | 'good' | 'warn' | 'bad' | 'accent' }) {
  return <span className={`badge ${tone}`}>{children}</span>;
}

export function Loading({ label = 'Loading…' }: { label?: string }) {
  return <div className="loading" role="status"><Loader2 size={18} className="spin" />{label}</div>;
}

export function ErrorBox({ error }: { error: string }) {
  return <div className="error-box" role="alert"><AlertTriangle size={16} />{error}</div>;
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="empty">{children}</div>;
}

const ACCENT = 'var(--accent)';
const axis = { stroke: 'var(--ink3)', fontSize: 11, tickLine: false, axisLine: false } as const;
const shortDay = (d: string) => new Date(d).toLocaleDateString(undefined, { day: 'numeric', month: 'short' });

function ChartTip({ active, payload, label, unit, fmt }: { active?: boolean; payload?: { value: number }[]; label?: string; unit: string; fmt: (s: string) => string }) {
  if (!active || !payload?.length) return null;
  return (
    <div className="chart-tip">
      <div className="muted">{label ? fmt(label) : ''}</div>
      <b>{payload[0].value.toLocaleString()}</b> {unit}
    </div>
  );
}

/** One measure over time: a single-hue area with a crosshair tooltip. */
export function TrendChart({ data, x, y, unit, height = 200, hourly = false }: { data: Record<string, unknown>[]; x: string; y: string; unit: string; height?: number; hourly?: boolean }) {
  const fmt = hourly ? (s: string) => new Date(s).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' }) : shortDay;
  return (
    <div style={{ height }} role="img" aria-label={`${unit} over time`}>
      <ResponsiveContainer>
        <AreaChart data={data} margin={{ top: 8, right: 8, bottom: 0, left: -18 }}>
          <defs>
            <linearGradient id={`g-${y}`} x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor={ACCENT} stopOpacity={0.22} />
              <stop offset="100%" stopColor={ACCENT} stopOpacity={0} />
            </linearGradient>
          </defs>
          <CartesianGrid vertical={false} stroke="var(--hairline)" />
          <XAxis dataKey={x} tickFormatter={fmt} {...axis} minTickGap={24} />
          <YAxis allowDecimals={false} {...axis} width={44} />
          <Tooltip content={<ChartTip unit={unit} fmt={fmt} />} cursor={{ stroke: 'var(--ink3)', strokeDasharray: '3 3' }} />
          <Area type="monotone" dataKey={y} stroke={ACCENT} strokeWidth={2} fill={`url(#g-${y})`} dot={false} activeDot={{ r: 4, strokeWidth: 2, stroke: 'var(--bg)' }} />
        </AreaChart>
      </ResponsiveContainer>
    </div>
  );
}

/** Counts per category, sorted largest first. Horizontal so labels stay readable. */
export function BreakdownBars({ data, unit, height }: { data: Record<string, number>; unit: string; height?: number }) {
  const rows = Object.entries(data).map(([k, n]) => ({ k: k.replace(/_/g, ' '), n })).sort((a, b) => b.n - a.n);
  if (!rows.length) return <Empty>No data yet</Empty>;
  const h = height ?? Math.max(80, rows.length * 30 + 10);
  return (
    <div style={{ height: h }} role="img" aria-label={`${unit} by category`}>
      <ResponsiveContainer>
        <BarChart data={rows} layout="vertical" margin={{ top: 0, right: 16, bottom: 0, left: 0 }} barCategoryGap={6}>
          <XAxis type="number" hide allowDecimals={false} />
          <YAxis type="category" dataKey="k" width={120} {...axis} tick={{ fill: 'var(--ink2)', fontSize: 12 }} />
          <Tooltip content={<ChartTip unit={unit} fmt={s => s} />} cursor={{ fill: 'var(--fill)' }} />
          <Bar dataKey="n" fill={ACCENT} radius={[0, 4, 4, 0]} maxBarSize={18} label={{ position: 'right', fill: 'var(--ink2)', fontSize: 11 }} />
        </BarChart>
      </ResponsiveContainer>
    </div>
  );
}

export function Pager({ offset, limit, total, onChange }: { offset: number; limit: number; total: number; onChange: (o: number) => void }) {
  if (total <= limit) return null;
  return (
    <div className="pager">
      <button className="btn sm" disabled={offset === 0} onClick={() => onChange(Math.max(0, offset - limit))}>Previous</button>
      <span className="muted">{offset + 1}–{Math.min(total, offset + limit)} of {total.toLocaleString()}</span>
      <button className="btn sm" disabled={offset + limit >= total} onClick={() => onChange(offset + limit)}>Next</button>
    </div>
  );
}
