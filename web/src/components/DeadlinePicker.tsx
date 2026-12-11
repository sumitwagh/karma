import { useEffect, useRef, useState } from 'react';
import { Calendar, ChevronDown, ChevronLeft, ChevronRight, ChevronUp, Check, Clock, Sun, Sunrise, X } from 'lucide-react';
import { WEEKDAY_LETTER, addDays, dkey, parseKey, relativeLabel, startOfMonth, startOfWeek, today } from '../lib/dates';
import { useDB } from '../lib/store';
import { play } from '../lib/sound';

/**
 * Deadline picker: big quick choices (Today, Tomorrow, Set a Date), a full-size month
 * calendar when you want a specific day, optional time and Remove. A popover on desktop,
 * a bottom sheet on phones.
 */
export function DeadlinePicker({ date, time, onChange, compact = false }: {
  date: string | null; time: string | null;
  onChange: (date: string | null, time: string | null) => void;
  /** Icon-only trigger when no date is set (quick add). */
  compact?: boolean;
}) {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  const overdue = date && date < dkey(today());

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
      <button type="button" className={`date-chip ${date ? 'set' : ''} ${overdue ? 'overdue' : ''}`} aria-haspopup="dialog" aria-expanded={open}
        aria-label={date ? `Deadline ${relativeLabel(date)}${time ? ' ' + time : ''}` : 'Set deadline'} title="Deadline" onClick={() => setOpen(o => !o)}>
        <Calendar size={date || !compact ? 13 : 16} />
        {(date || !compact) && <span>{date ? `${relativeLabel(date)}${time ? ' · ' + time : ''}` : 'Deadline'}</span>}
      </button>
      {open && (
        <>
          <div className="sheet-scrim" onClick={() => setOpen(false)} />
          <div className="popover deadline-pop" role="dialog" aria-label="Deadline">
            <div className="sheet-grab" aria-hidden />
            <DeadlinePanel date={date} time={time} onChange={onChange} onDone={() => setOpen(false)} />
          </div>
        </>
      )}
    </div>
  );
}

export function DeadlinePanel({ date, time, onChange, onDone }: { date: string | null; time: string | null; onChange: (d: string | null, t: string | null) => void; onDone: () => void }) {
  const t0 = today();
  const tk = dkey(t0), tm = dkey(addDays(t0, 1));
  const custom = !!date && date !== tk && date !== tm;
  const [showCal, setShowCal] = useState(custom);
  const pick = (d: string) => { play('tap'); onChange(d, time); onDone(); };
  const wd = (d: Date) => d.toLocaleDateString(undefined, { weekday: 'short' });
  return (
    <div className="deadline-panel">
      <div className="choice-group">
        <button className={`choice ${date === tk ? 'on' : ''}`} onClick={() => pick(tk)}>
          <span className="ico" style={{ ['--c' as string]: 'var(--warning)' }}><Sun size={15} /></span>
          <span className="grow">Today</span><span className="muted">{wd(t0)}</span>{date === tk && <Check size={15} className="ok" />}
        </button>
        <button className={`choice ${date === tm ? 'on' : ''}`} onClick={() => pick(tm)}>
          <span className="ico" style={{ ['--c' as string]: 'var(--flame)' }}><Sunrise size={15} /></span>
          <span className="grow">Tomorrow</span><span className="muted">{wd(addDays(t0, 1))}</span>{date === tm && <Check size={15} className="ok" />}
        </button>
        <button className={`choice ${custom ? 'on' : ''}`} aria-expanded={showCal} onClick={() => setShowCal(s => !s)}>
          <span className="ico" style={{ ['--c' as string]: 'var(--accent)' }}><Calendar size={15} /></span>
          <span className="grow">Set a Date</span>
          {custom && <span className="muted">{parseKey(date!).toLocaleDateString(undefined, { weekday: 'short', day: 'numeric', month: 'short' })}</span>}
          {showCal ? <ChevronUp size={15} className="muted" /> : <ChevronDown size={15} className="muted" />}
        </button>
      </div>
      {showCal && <BigCalendar value={date} onPick={d => { play('tap'); onChange(d, time); }} />}
      {date && (
        <>
          <label className="choice-group time-row">
            <Clock size={15} className="muted" />
            <span className="grow">Time</span>
            <input type="time" value={time ?? ''} onChange={e => onChange(date, e.target.value || null)} aria-label="Time" />
            {time && <button className="icon-btn" style={{ width: 26, height: 26 }} aria-label="Clear time" onClick={e => { e.preventDefault(); onChange(date, null); }}><X size={13} /></button>}
          </label>
          <button className="remove-date" onClick={() => { play('uncheck'); onChange(null, null); onDone(); }}><X size={14} /> Remove date</button>
        </>
      )}
    </div>
  );
}

/** A full-size month grid (not the browser's tiny native picker). */
export function BigCalendar({ value, onPick }: { value: string | null; onPick: (d: string) => void }) {
  const weekStartsOn = useDB(d => d.settings.weekStartsOn);
  const [month, setMonth] = useState(startOfMonth(value ? parseKey(value) : today()));
  const start = startOfWeek(month, weekStartsOn);
  const days = Array.from({ length: 42 }, (_, i) => addDays(start, i));
  const shown = days[35].getMonth() !== month.getMonth() ? days.slice(0, 35) : days;
  const tk = dkey(today());
  return (
    <div className="big-cal">
      <div className="row" style={{ marginBottom: 6 }}>
        <b className="grow" style={{ fontFamily: 'var(--serif)', fontSize: 16 }}>{month.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })}</b>
        <button className="icon-btn" aria-label="Previous month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() - 1, 1))}><ChevronLeft size={16} /></button>
        <button className="icon-btn" aria-label="Next month" onClick={() => setMonth(new Date(month.getFullYear(), month.getMonth() + 1, 1))}><ChevronRight size={16} /></button>
      </div>
      <div className="big-cal-grid">
        {Array.from({ length: 7 }, (_, i) => <span key={i} className="dow">{WEEKDAY_LETTER[(i + weekStartsOn) % 7]}</span>)}
        {shown.map(d => {
          const k = dkey(d);
          return (
            <button key={k} className={`${k === value ? 'sel' : ''} ${k === tk ? 'today' : ''} ${d.getMonth() !== month.getMonth() ? 'other' : ''} ${k < tk ? 'past' : ''}`}
              aria-label={d.toDateString()} aria-pressed={k === value} onClick={() => onPick(k)}>{d.getDate()}</button>
          );
        })}
      </div>
    </div>
  );
}
