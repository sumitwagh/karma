import { useEffect, useMemo, useRef, useState, useSyncExternalStore, type FormEvent } from 'react';
import { KeyRound, Lock, ShieldCheck } from 'lucide-react';
import type { DB, Task } from '../lib/types';
import { useDB } from '../lib/store';
import { play } from '../lib/sound';
import { toast } from '../lib/feedback';
import { Modal } from '../components/ui';
import {
  changePassword, hasPassword, isHiddenTask, isUnlocked, lockList, lockNow, lockTask, resetPassword,
  saltOf, setPassword, unlock, unlockOlder, useLockbox,
} from '../lib/lockbox';

/**
 * Lock UI: password setup, unlock prompts, the locked-list screen and settings.
 * Any action that needs the password goes through requireUnlock().
 */

type Sheet = null | { kind: 'setup' | 'unlock' | 'change' | 'reset'; then?: () => void } | { kind: 'older'; blob: string };
let sheet: Sheet = null;
const subs = new Set<() => void>();
const setSheet = (s: Sheet) => { sheet = s; subs.forEach(f => f()); };
const useSheet = () => useSyncExternalStore(cb => { subs.add(cb); return () => subs.delete(cb); }, () => sheet);

/** Run `then` once the lock is set up and unlocked, asking for the password if needed. */
export function requireUnlock(then: () => void) {
  if (!hasPassword()) { setSheet({ kind: 'setup', then }); return; }
  if (!isUnlocked()) { setSheet({ kind: 'unlock', then }); return; }
  then();
}

export const openLockSettings = (kind: 'setup' | 'change' | 'reset') => setSheet({ kind });

/** Tasks the user may see: everything except encrypted tasks of locked lists. */
export function useVisibleTasks(): Task[] {
  const tasks = useDB(d => d.tasks);
  return useMemo(() => tasks.filter(t => !isHiddenTask(t)), [tasks]);
}
export const visibleTasks = (d: DB) => d.tasks.filter(t => !isHiddenTask(t));

// ——— Actions with confirmation toasts ———

export function toggleTaskLock(t: Task) {
  requireUnlock(() => {
    lockTask(t.id, !t.locked);
    play(t.locked ? 'uncheck' : 'success');
    toast(t.locked ? 'Lock removed' : 'Task locked — notes and checklist are encrypted');
  });
}

export function toggleListLock(id: string, locked: boolean, name: string) {
  requireUnlock(() => {
    lockList(id, !locked);
    play(locked ? 'uncheck' : 'success');
    toast(locked ? `Lock removed from “${name}”` : `“${name}” is locked`);
  });
}

// ——— Shared password field ———

function PasswordField({ value, onChange, label, autoFocus, autoComplete = 'current-password', name }: {
  value: string; onChange: (v: string) => void; label: string; autoFocus?: boolean; autoComplete?: string; name?: string;
}) {
  return (
    <label className="lk-field">
      <span>{label}</span>
      <input className="field" type="password" value={value} autoFocus={autoFocus} autoComplete={autoComplete} name={name}
        onChange={e => onChange(e.target.value)} spellCheck={false} />
    </label>
  );
}

const strongEnough = (p: string) => p.length >= 6;

// ——— Inline unlock (locked list screen, locked task notes) ———

export function UnlockPrompt({ title, text, compact }: { title: string; text: string; compact?: boolean }) {
  const lb = useLockbox();
  const hint = useDB(d => d.settings.lockHint);
  const [pw, setPw] = useState('');
  const [shake, setShake] = useState(0);
  const [showHint, setShowHint] = useState(false);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!pw || lb.busy) return;
    const ok = await unlock(pw);
    if (!ok) { setShake(s => s + 1); play('uncheck'); setPw(''); } else { play('success'); setPw(''); }
  };
  return (
    <form className={`lk-prompt ${compact ? 'compact' : ''}`} onSubmit={e => void submit(e)}>
      <div className="lk-icon"><Lock size={compact ? 20 : 30} /></div>
      <h2>{title}</h2>
      <p className="muted">{text}</p>
      <div className="lk-row" key={shake} style={shake ? { animation: 'shake 0.4s' } : undefined}>
        <input className="field" type="password" placeholder="Password" aria-label="Password" value={pw} autoComplete="current-password"
          onChange={e => setPw(e.target.value)} autoFocus={!compact} />
        <button className="btn primary" disabled={!pw || lb.busy}>{lb.busy ? 'Unlocking…' : 'Unlock'}</button>
      </div>
      {lb.error && <div className="tiny" style={{ color: 'var(--danger)' }} role="alert">{lb.error}</div>}
      <div className="lk-links">
        {hint && <button type="button" className="btn ghost sm" onClick={() => setShowHint(s => !s)}>{showHint ? `Hint: ${hint}` : 'Show hint'}</button>}
        <button type="button" className="btn ghost sm" onClick={() => openLockSettings('reset')}>Forgot password?</button>
      </div>
    </form>
  );
}

/** Shown instead of a locked list's tasks while locked. */
export function LockedListScreen({ name }: { name: string }) {
  if (!hasPassword()) return null;
  return (
    <div className="lk-screen">
      <UnlockPrompt title={`${name} is locked`} text="Enter your lock password to see its tasks. The same password opens locked items on all your devices." />
    </div>
  );
}

/** In a locked task's detail pane, where the notes and checklist would be. */
export function LockedTaskContent({ task }: { task: Task }) {
  const settingsCheck = useDB(d => d.settings.lockCheck);
  const lb = useLockbox();
  const older = !!task.sealed && saltOf(task.sealed) !== saltOf(settingsCheck);
  if (lb.unlocked && older) {
    return (
      <div className="lk-card">
        <KeyRound size={18} />
        <div className="grow">
          <b>Locked with an earlier password</b>
          <span className="tiny muted">Your password was reset after this task was locked. Enter the old password to open it.</span>
        </div>
        <button className="btn sm" onClick={() => setSheet({ kind: 'older', blob: task.sealed! })}>Open</button>
      </div>
    );
  }
  return <UnlockPrompt compact title="Notes are locked" text="Enter your password to see this task’s notes and checklist." />;
}

// ——— Sheets ———

export function LockSheets() {
  const s = useSheet();
  if (!s) return null;
  const close = () => setSheet(null);
  if (s.kind === 'older') return <OlderSheet blob={s.blob} onClose={close} />;
  if (s.kind === 'setup') return <SetupSheet onDone={() => { close(); s.then?.(); }} onClose={close} />;
  if (s.kind === 'unlock') return <UnlockSheet onDone={() => { close(); s.then?.(); }} onClose={close} />;
  if (s.kind === 'change') return <ChangeSheet onClose={close} />;
  return <ResetSheet onClose={close} />;
}

function SetupSheet({ onDone, onClose }: { onDone: () => void; onClose: () => void }) {
  const lb = useLockbox();
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const [hint, setHint] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!strongEnough(pw)) { setErr('Use at least 6 characters.'); return; }
    if (pw !== pw2) { setErr('The passwords don’t match.'); return; }
    if (hint.trim() && hint.toLowerCase().includes(pw.toLowerCase())) { setErr('The hint shouldn’t contain the password.'); return; }
    await setPassword(pw, hint);
    play('success');
    onDone();
  };
  return (
    <Modal title="Set a lock password" onClose={onClose}>
      <form className="lk-form" onSubmit={e => void submit(e)}>
        <div className="lk-intro"><ShieldCheck size={22} /><p>One password locks any list or task, on every device you sign in to. Locked content is encrypted before it’s saved or synced — nobody can read it without this password, including us.</p></div>
        <input type="text" name="username" autoComplete="username" value="Karma locked items" readOnly hidden />
        <PasswordField label="Password" value={pw} onChange={setPw} autoFocus autoComplete="new-password" />
        <PasswordField label="Verify" value={pw2} onChange={setPw2} autoComplete="new-password" />
        <label className="lk-field"><span>Hint (optional)</span><input className="field" value={hint} maxLength={120} onChange={e => setHint(e.target.value)} /></label>
        <p className="tiny muted">If you forget this password, locked items can’t be recovered. You can set a new password, but items locked with the old one stay locked with it.</p>
        {err && <div className="tiny" style={{ color: 'var(--danger)' }} role="alert">{err}</div>}
        <button className="btn primary" disabled={lb.busy || !pw || !pw2}>{lb.busy ? 'Setting up…' : 'Set password'}</button>
      </form>
    </Modal>
  );
}

function UnlockSheet({ onDone, onClose }: { onDone: () => void; onClose: () => void }) {
  const unlocked = useLockbox().unlocked;
  const first = useRef(unlocked);
  useEffect(() => { if (unlocked && !first.current) onDone(); }, [unlocked, onDone]);
  return (
    <Modal title="Unlock" onClose={onClose}>
      <UnlockPrompt compact title="Enter your lock password" text="Locked lists and tasks open on this device until it locks again." />
    </Modal>
  );
}

function ChangeSheet({ onClose }: { onClose: () => void }) {
  const lb = useLockbox();
  const [cur, setCur] = useState('');
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const [hint, setHint] = useState(useDB(d => d.settings.lockHint));
  const [err, setErr] = useState<string | null>(null);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!strongEnough(pw)) { setErr('Use at least 6 characters.'); return; }
    if (pw !== pw2) { setErr('The new passwords don’t match.'); return; }
    if (await changePassword(cur, pw, hint)) { play('success'); toast('Lock password changed'); onClose(); }
  };
  return (
    <Modal title="Change lock password" onClose={onClose}>
      <form className="lk-form" onSubmit={e => void submit(e)}>
        <input type="text" name="username" autoComplete="username" value="Karma locked items" readOnly hidden />
        <PasswordField label="Current password" value={cur} onChange={setCur} autoFocus />
        <PasswordField label="New password" value={pw} onChange={setPw} autoComplete="new-password" />
        <PasswordField label="Verify" value={pw2} onChange={setPw2} autoComplete="new-password" />
        <label className="lk-field"><span>Hint (optional)</span><input className="field" value={hint} maxLength={120} onChange={e => setHint(e.target.value)} /></label>
        <p className="tiny muted">Every locked list and task is re-encrypted with the new password.</p>
        {(err || lb.error) && <div className="tiny" style={{ color: 'var(--danger)' }} role="alert">{err || lb.error}</div>}
        <button className="btn primary" disabled={lb.busy || !cur || !pw}>{lb.busy ? 'Changing…' : 'Change password'}</button>
      </form>
    </Modal>
  );
}

function ResetSheet({ onClose }: { onClose: () => void }) {
  const lb = useLockbox();
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const [hint, setHint] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!strongEnough(pw)) { setErr('Use at least 6 characters.'); return; }
    if (pw !== pw2) { setErr('The passwords don’t match.'); return; }
    await resetPassword(pw, hint);
    play('success');
    toast('New lock password set');
    onClose();
  };
  return (
    <Modal title="Reset lock password" onClose={onClose}>
      <form className="lk-form" onSubmit={e => void submit(e)}>
        <div className="lk-intro warn"><KeyRound size={22} /><p>Your old password can’t be recovered. A new password protects anything you lock from now on. Lists and tasks already locked stay locked with the <b>old</b> password — you can still open them if you remember it.</p></div>
        <input type="text" name="username" autoComplete="username" value="Karma locked items" readOnly hidden />
        <PasswordField label="New password" value={pw} onChange={setPw} autoFocus autoComplete="new-password" />
        <PasswordField label="Verify" value={pw2} onChange={setPw2} autoComplete="new-password" />
        <label className="lk-field"><span>Hint (optional)</span><input className="field" value={hint} maxLength={120} onChange={e => setHint(e.target.value)} /></label>
        {err && <div className="tiny" style={{ color: 'var(--danger)' }} role="alert">{err}</div>}
        <button className="btn primary" disabled={lb.busy || !pw || !pw2}>Set new password</button>
      </form>
    </Modal>
  );
}

function OlderSheet({ blob, onClose }: { blob: string; onClose: () => void }) {
  const lb = useLockbox();
  const [pw, setPw] = useState('');
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (await unlockOlder(pw, blob)) { play('success'); toast('Opened — it’s now protected by your current password'); onClose(); }
  };
  return (
    <Modal title="Earlier password" onClose={onClose}>
      <form className="lk-form" onSubmit={e => void submit(e)}>
        <p className="muted">This was locked before your password was reset. Enter the password you used then. Afterwards it’s protected by your current password.</p>
        <PasswordField label="Earlier password" value={pw} onChange={setPw} autoFocus />
        {lb.error && <div className="tiny" style={{ color: 'var(--danger)' }} role="alert">{lb.error}</div>}
        <button className="btn primary" disabled={lb.busy || !pw}>{lb.busy ? 'Opening…' : 'Open'}</button>
      </form>
    </Modal>
  );
}

// ——— Small pieces ———

export function LockNowButton({ className = 'btn ghost sm' }: { className?: string }) {
  const lb = useLockbox();
  if (!lb.unlocked) return null;
  return <button className={className} onClick={() => { void lockNow(); play('uncheck'); toast('Locked'); }} title="Lock now"><Lock size={14} /> Lock now</button>;
}
