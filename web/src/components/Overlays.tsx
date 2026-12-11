import { useEffect, useMemo } from 'react';
import { dismissCelebration, dismissToast, useCelebration, useToasts } from '../lib/feedback';

const COLORS = ['#C9912A', '#B5652B', '#2F7FA6', '#2F8F5B', '#C75B8A', '#7E5BA6'];

export function CelebrationOverlay() {
  const c = useCelebration();
  useEffect(() => {
    if (!c) return;
    const t = setTimeout(dismissCelebration, c.big ? 4200 : 2600);
    return () => clearTimeout(t);
  }, [c]);
  const pieces = useMemo(() => Array.from({ length: c?.big ? 36 : 18 }, (_, i) => ({
    x: `${Math.cos(i * 2.4) * (90 + (i % 5) * 30)}px`,
    y: `${Math.sin(i * 2.4) * (90 + (i % 7) * 22) - 40}px`,
    r: `${(i * 97) % 540}deg`,
    color: COLORS[i % COLORS.length],
    delay: `${(i % 6) * 0.03}s`,
  })), [c]);
  if (!c) return null;
  return (
    <div className="celebrate-back" onClick={dismissCelebration} role="status" aria-live="polite">
      <div className="celebrate" key={c.id}>
        {pieces.map((p, i) => (
          <i key={i} className="confetti" style={{ background: p.color, animationDelay: p.delay, ['--x' as string]: p.x, ['--y' as string]: p.y, ['--r' as string]: p.r }} />
        ))}
        {c.badge ? <div className="medal-big">{c.badge}</div> : <div className="em">{c.emoji}</div>}
        <h2>{c.title}</h2>
        <p>{c.message}</p>
        <button className="btn primary" onClick={dismissCelebration}>Continue</button>
      </div>
    </div>
  );
}

export function Toasts() {
  const toasts = useToasts();
  return (
    <div className="toasts" aria-live="polite">
      {toasts.map(t => (
        <div className="toast" key={t.id}>
          <span>{t.text}</span>
          {t.undo && <button onClick={() => { t.undo!(); dismissToast(t.id); }}>Undo</button>}
        </div>
      ))}
    </div>
  );
}
