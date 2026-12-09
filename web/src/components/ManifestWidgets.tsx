import { useEffect, useState } from 'react';
import { useDB } from '../lib/store';
import { useVault } from '../lib/vault';
import { cat, daysLeft, daysLeftText, percent, progress, streak } from '../lib/manifest';

export function Ring({ value, size, stroke, color, children }: { value: number; size: number; stroke: number; color: string; children?: React.ReactNode }) {
  const [shown, setShown] = useState(0);
  useEffect(() => { const t = requestAnimationFrame(() => setShown(value)); return () => cancelAnimationFrame(t); }, [value]);
  const r = (size - stroke) / 2, c = 2 * Math.PI * r;
  return (
    <div style={{ position: 'relative', width: size, height: size, flex: 'none' }} role="img" aria-label={`${Math.round(value * 100)} percent`}>
      <svg width={size} height={size} style={{ transform: 'rotate(-90deg)' }}>
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeOpacity={0.15} strokeWidth={stroke} />
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeWidth={stroke} strokeLinecap="round" strokeDasharray={c}
          strokeDashoffset={c * (1 - Math.min(1, shown))} style={{ transition: 'stroke-dashoffset 0.9s var(--ease)' }} />
      </svg>
      <div style={{ position: 'absolute', inset: 0, display: 'grid', placeItems: 'center', textAlign: 'center' }}>{children}</div>
    </div>
  );
}


/** Compact widget for pinned goals on the Today page (the in-app dashboard widget). */
export function ManifestMiniWidgets() {
  const pinned = useDB(d => d.manifestations).filter(m => m.pinned && m.status !== 'completed');
  const locked = useDB(d => d.settings.manifestLock);
  const vault = useVault();
  if (locked && vault.locked) return null;
  if (!pinned.length) return null;
  return (
    <div className="mini-widgets">
      {pinned.map(m => {
        const c = cat(m.category);
        const left = daysLeft(m);
        return (
          <a key={m.id} className="mini-widget" href={`#/manifest/${m.id}`} style={{ ['--c' as string]: c.color }}>
            <Ring value={progress(m)} size={44} stroke={5} color={c.color}><b style={{ fontSize: 11 }}>{percent(m)}%</b></Ring>
            <div style={{ minWidth: 0 }}>
              <div className="truncate" style={{ fontWeight: 600, fontSize: 13.5 }}>{m.title}</div>
              <div className="tiny muted row" style={{ gap: 8 }}>{left !== null && <span>{daysLeftText(left)}</span>}<span style={{ color: 'var(--flame)' }}>🔥 {streak(m)}</span></div>
            </div>
          </a>
        );
      })}
    </div>
  );
}
