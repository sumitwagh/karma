import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Check, Flag, X } from 'lucide-react';
import type { Priority } from '../lib/types';
import { play } from '../lib/sound';

const WORDMARK = "M159.9 113V153.6Q165.9 144.5 175.9 139.5Q185.9 134.4 199.4 134.4Q216.4 134.4 229 142.7Q241.6 151.1 248.2 165.4Q254.8 179.6 254.8 197.2Q254.8 216.7 247.5 230.8Q240.2 244.9 227.5 252.3Q214.7 259.7 198.3 259.7Q188.4 259.7 179.6 257.5V223.8Q182.6 224.6 186.5 224.6Q197.5 224.6 204.3 217.6Q211.2 210.6 211.2 198.3Q211.2 186.5 204.2 178.8Q197.2 171.1 185.7 171.1Q173 171.1 166.5 179.6Q159.9 188.1 159.9 201V280H118.5V241.9Q112.2 251.5 101.2 257Q90.2 262.4 75.7 262.4Q58.7 262.4 45.8 254.4Q32.9 246.3 26.1 231.6Q19.2 216.9 19.2 198.3Q19.2 169.5 34.8 151.9Q50.5 134.4 77.3 134.4Q91.6 134.4 102 139.5Q112.4 144.5 118.5 153.6V113H0V77.1H274V113ZM118.5 198.3Q118.5 187 111.1 178.9Q103.7 170.9 90.8 170.9Q78.7 170.9 70.8 178.5Q62.8 186.2 62.8 198.6Q62.8 211.2 70.5 218.7Q78.2 226.2 90.5 226.2Q103.4 226.2 110.9 217.9Q118.5 209.5 118.5 198.3ZM505.2 113H478.3V280H434.9V187.9H399.6V200.7Q399.6 230.1 384.3 246.7Q369.1 263.3 340.3 263.3Q322.5 263.3 308.8 256.4Q295.1 249.6 287.7 236.9Q280.3 224.3 280.3 207.6Q280.3 180.7 297.7 166.7Q315.1 152.8 342 152.8H359.5V113H264.6V77.1H505.2ZM434.9 113H399.6V152.8H434.9ZM359.5 187.9H343.1Q332.9 187.9 326.6 193.1Q320.3 198.3 320.3 207.6Q320.3 216.7 325.7 221.7Q331 226.8 339.5 226.8Q349.1 226.8 354.3 220.4Q359.5 213.9 359.5 202.9ZM438.2 83.9V59.5Q438.2 34.3 450.9 17.1Q463.5 0 492.8 0Q519.1 0 533.1 15.1Q547.1 30.2 545.7 56.2H508.2Q508.4 46.3 504.6 41Q500.8 35.7 493.6 35.7Q485.7 35.7 482 41.4Q478.3 47.2 478.3 59V83.9Z";

/** Karma wordmark: कर्म (karma) in Devanagari. `size` is the slot height used by the old ring mark. */
export function KarmaMark({ size = 28, ring = 'currentColor' }: { size?: number; ring?: string; glow?: boolean }) {
  const w = size * 1.35;
  return (
    <svg width={w} height={size} viewBox="0 0 546 280" preserveAspectRatio="xMidYMid meet" aria-label="Karma" role="img">
      <path d={WORDMARK} fill={ring} />
    </svg>
  );
}

export function KarmaAppIcon({ size = 72 }: { size?: number }) {
  return (
    <div style={{ width: size, height: size, borderRadius: size * 0.225, display: 'grid', placeItems: 'center', flex: 'none',
      background: 'linear-gradient(180deg, #FAF8EE, #ECE8D6)', boxShadow: '0 8px 24px rgba(31,36,23,0.18)' }}>
      <svg width={size * 0.64} viewBox="0 0 546 280" aria-label="Karma" role="img"><path d={WORDMARK} fill="#1F2417" /></svg>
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
