import { useRef, useState } from 'react';

/**
 * Horizontal swipe for touch/pen (mouse is ignored, so desktop clicks and text selection
 * are untouched). Locks to an axis after a few pixels so vertical scrolling still works.
 */
export function useSwipe(opts: { onRight?: () => void; onLeft?: () => void; threshold?: number }) {
  const threshold = opts.threshold ?? 84;
  const [dx, setDx] = useState(0);
  const [dragging, setDragging] = useState(false);
  const start = useRef<{ x: number; y: number; axis: 'x' | 'y' | null; id: number } | null>(null);
  const swiped = useRef(false);

  const handlers = {
    onPointerDown: (e: React.PointerEvent) => {
      if (e.pointerType === 'mouse') return;
      start.current = { x: e.clientX, y: e.clientY, axis: null, id: e.pointerId };
      swiped.current = false;
    },
    onPointerMove: (e: React.PointerEvent) => {
      const s = start.current;
      if (!s || s.id !== e.pointerId) return;
      const mx = e.clientX - s.x, my = e.clientY - s.y;
      if (!s.axis) {
        if (Math.abs(mx) < 8 && Math.abs(my) < 8) return;
        s.axis = Math.abs(mx) > Math.abs(my) * 1.2 ? 'x' : 'y';
        if (s.axis === 'x') { setDragging(true); try { (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId); } catch { /* synthetic or ended pointer */ } }
      }
      if (s.axis !== 'x') return;
      // Rubber-band past the threshold.
      const limited = Math.sign(mx) * (Math.abs(mx) < threshold ? Math.abs(mx) : threshold + (Math.abs(mx) - threshold) * 0.35);
      if ((mx > 0 && !opts.onRight) || (mx < 0 && !opts.onLeft)) { setDx(mx * 0.15); return; }
      setDx(limited);
    },
    onPointerUp: () => {
      const s = start.current;
      start.current = null;
      if (s?.axis === 'x') {
        swiped.current = true;
        if (dx >= threshold) opts.onRight?.();
        else if (dx <= -threshold) opts.onLeft?.();
      }
      setDragging(false);
      setDx(0);
    },
    onPointerCancel: () => { start.current = null; setDragging(false); setDx(0); },
    /** Swallow the click that ends a swipe so the row doesn't open. */
    onClickCapture: (e: React.MouseEvent) => { if (swiped.current) { e.stopPropagation(); e.preventDefault(); swiped.current = false; } },
  };
  return { dx, dragging, armed: Math.abs(dx) >= threshold, handlers };
}
