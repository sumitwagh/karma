import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Check, Flag, X } from 'lucide-react';
import type { Priority } from '../lib/types';
import { play } from '../lib/sound';

/** Karma mark: an open ring (the action) with a glowing saffron point (the moment of letting go). */
export function KarmaMark({ size = 28, ring = 'currentColor', glow = true }: { size?: number; ring?: string; glow?: boolean }) {
  const line = size * 0.13;
  const r = ((size - line) / 2) * 0.9;
  const c = size / 2;
  const gapStart = -78, gapEnd = -16; // degrees, 0 = 3 o'clock, clockwise
  const rad = (d: number) => (d * Math.PI) / 180;
  const p = (d: number) => [c + r * Math.cos(rad(d)), c + r * Math.sin(rad(d))];
  const [x1, y1] = p(gapEnd);
  const [x2, y2] = p(gapStart + 360);
  const a = rad((gapStart + gapEnd) / 2 + 4);
  const dr = r + line * 0.15;
  const id = `kg${size}`;
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} aria-label="Karma" role="img" style={{ overflow: 'visible' }}>
      <defs>
        <radialGradient id={id}><stop offset="0" stopColor="#FDE047" /><stop offset="1" stopColor="#F97316" /></radialGradient>
        {glow && <filter id={id + 'f'} x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation={line * 0.6} /></filter>}
      </defs>
      <path d={`M ${x1} ${y1} A ${r} ${r} 0 1 1 ${x2} ${y2}`} fill="none" stroke={ring} strokeWidth={line} strokeLinecap="round" />
      {glow && <circle cx={c + Math.cos(a) * dr} cy={c + Math.sin(a) * dr} r={line * 1.1} fill="#F97316" opacity={0.6} filter={`url(#${id}f)`} />}
      <circle cx={c + Math.cos(a) * dr} cy={c + Math.sin(a) * dr} r={line * 0.95} fill={`url(#${id})`} />
    </svg>
  );
}

export function KarmaAppIcon({ size = 72 }: { size?: number }) {
  return (
    <div style={{ width: size, height: size, borderRadius: size * 0.23, display: 'grid', placeItems: 'center', flex: 'none',
      background: 'linear-gradient(160deg, #3A3480, #100E2A)', boxShadow: '0 8px 24px rgba(16,14,42,0.35)' }}>
      <KarmaMark size={size * 0.58} ring="#F5F1E8" />
    </div>
  );
}

const SPARK_ANGLES = [0, 60, 120, 180, 240, 300];

export function Checkbox({ checked, onChange, color, round, priority = 0, label }: {
  checked: boolean; onChange: () => void; color?: string; round?: boolean; priority?: Priority; label?: string;
}) {
  const [pop, setPop] = useState(false);
  const prev = useRef(checked);
  useEffect(() => {
    if (checked && !prev.current) { setPop(true); const t = setTimeout(() => setPop(false), 600); prev.current = checked; return () => clearTimeout(t); }
    prev.current = checked;
  }, [checked]);
  const prioColor = priority ? `var(--p${priority})` : undefined;
  return (
    <button
      type="button" role="checkbox" aria-checked={checked} aria-label={label ?? (checked ? 'Mark not done' : 'Mark done')}
      className={`check ${round ? 'round' : ''} ${checked ? 'on' : ''} ${pop ? 'pop' : ''} ${!checked && priority ? 'p' + priority : ''}`}
      style={{ ['--c' as string]: color ?? prioColor ?? 'var(--accent)' }}
      onClick={e => { e.stopPropagation(); onChange(); }}
    >
      <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="white" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
      <span className="ripple" />
      {SPARK_ANGLES.map(a => <span key={a} className="spark" style={{ ['--a' as string]: `${a}deg` }} />)}
    </button>
  );
}

export const PRIORITY_NAMES = ['None', 'Low', 'Medium', 'High'];

export function PriorityFlag({ p, size = 14 }: { p: Priority; size?: number }) {
  return <Flag size={size} className={`flag-${p}`} fill={p ? 'currentColor' : 'none'} strokeWidth={2} />;
}

/** TickTick-style priority picker: four flags in a row. */
export function PriorityPicker({ value, onChange }: { value: Priority; onChange: (p: Priority) => void }) {
  return (
    <div>
      <div className="tiny muted" style={{ fontWeight: 600, marginBottom: 8 }}>Priority</div>
      <div className="prio-row">
        {([3, 2, 1, 0] as Priority[]).map(p => (
          <button key={p} type="button" title={`${PRIORITY_NAMES[p]} priority`} aria-label={`${PRIORITY_NAMES[p]} priority`}
            className={`prio-btn ${value === p ? 'on' : ''}`} onClick={() => { play('tap'); onChange(p); }}>
            <PriorityFlag p={p} size={18} />
          </button>
        ))}
      </div>
    </div>
  );
}

export function PriorityButton({ value, onChange, align = 'right' }: { value: Priority; onChange: (p: Priority) => void; align?: 'left' | 'right' }) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => { if (!ref.current?.contains(e.target as Node)) setOpen(false); };
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') setOpen(false); };
    document.addEventListener('mousedown', close);
    document.addEventListener('keydown', esc);
    return () => { document.removeEventListener('mousedown', close); document.removeEventListener('keydown', esc); };
  }, [open]);
  return (
    <div className="popover-wrap" ref={ref}>
      <button type="button" className="icon-btn" title={`Priority: ${PRIORITY_NAMES[value]}`} aria-label={`Priority: ${PRIORITY_NAMES[value]}`} onClick={() => setOpen(o => !o)}>
        <PriorityFlag p={value} size={16} />
      </button>
      {open && (
        <div className="popover" style={align === 'left' ? { left: 0, right: 'auto' } : undefined}>
          <PriorityPicker value={value} onChange={p => { onChange(p); setOpen(false); }} />
        </div>
      )}
    </div>
  );
}

export function Switch({ checked, onChange, label }: { checked: boolean; onChange: (v: boolean) => void; label: string }) {
  return (
    <label className="switch" aria-label={label}>
      <input type="checkbox" checked={checked} onChange={e => onChange(e.target.checked)} />
      <span />
    </label>
  );
}

export function Segmented<T extends string>({ value, options, onChange }: { value: T; options: { value: T; label: string }[]; onChange: (v: T) => void }) {
  return (
    <div className="segmented" role="tablist">
      {options.map(o => (
        <button key={o.value} role="tab" aria-selected={value === o.value} className={value === o.value ? 'on' : ''} onClick={() => onChange(o.value)}>{o.label}</button>
      ))}
    </div>
  );
}

export function Modal({ title, onClose, children, action }: { title: string; onClose: () => void; children: ReactNode; action?: ReactNode }) {
  useEffect(() => {
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    document.addEventListener('keydown', esc);
    return () => document.removeEventListener('keydown', esc);
  }, [onClose]);
  return (
    <div className="modal-back" onMouseDown={e => { if (e.target === e.currentTarget) onClose(); }}>
      <div className="modal" role="dialog" aria-label={title}>
        <div className="modal-head">
          <button className="icon-btn" onClick={onClose} aria-label="Close"><X size={18} /></button>
          <h2>{title}</h2>
          <div style={{ minWidth: 32, display: 'flex', justifyContent: 'flex-end' }}>{action}</div>
        </div>
        <div className="modal-body">{children}</div>
      </div>
    </div>
  );
}

export function Empty({ icon, title, text, color = 'var(--accent)', children }: { icon: ReactNode; title: string; text: string; color?: string; children?: ReactNode }) {
  return (
    <div className="empty">
      <div className="glyph" style={{ background: `color-mix(in srgb, ${color} 12%, transparent)`, color }}>{icon}</div>
      <h3>{title}</h3>
      <div>{text}</div>
      {children && <div style={{ marginTop: 18 }}>{children}</div>}
    </div>
  );
}

export function Stepper({ value, onChange, min, max, step = 1 }: { value: number; onChange: (v: number) => void; min: number; max: number; step?: number }) {
  return (
    <div className="stepper">
      <button aria-label="Decrease" onClick={() => onChange(Math.max(min, value - step))}>−</button>
      <span>{value}</span>
      <button aria-label="Increase" onClick={() => onChange(Math.min(max, value + step))}>+</button>
    </div>
  );
}

export function Ring({ value, size = 44, stroke = 3, color }: { value: number; size?: number; stroke?: number; color: string }) {
  const r = (size - stroke) / 2;
  const c = 2 * Math.PI * r;
  return (
    <svg width={size} height={size} className="ring" style={{ transform: 'rotate(-90deg)' }}>
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--dot)" strokeWidth={stroke} />
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeWidth={stroke} strokeLinecap="round"
        strokeDasharray={c} strokeDashoffset={c * (1 - Math.min(1, value))} style={{ transition: 'stroke-dashoffset 0.5s var(--ease)' }} />
    </svg>
  );
}

export { Check, X };
