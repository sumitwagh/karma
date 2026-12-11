import { useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { AlertTriangle, Apple, Cloud, CloudOff, HardDrive, KeyRound, Laptop, LogOut, Mail, Monitor, RefreshCw, ShieldCheck, Smartphone, Trash2 } from 'lucide-react';
import { Modal } from '../components/ui';
import { toast } from '../lib/feedback';
import { appleOnWeb, cloudConfigured } from '../cloud/config';
import {
  changeEmail, closeAuth, deleteAccount, friendly, listDevices, loadProfile, openAuth, sendReset, setNewPassword, signIn,
  signInWithApple, signOut, signOutDevice, signUp, thisDevice, updateName, useAuth, type Device,
} from '../cloud/auth';
import { resolveMerge, syncNow, useSync } from '../cloud/sync';

const LEGAL = { privacy: '/privacy', terms: '/terms', support: '/support' };

export function LegalLinks({ style }: { style?: React.CSSProperties }) {
  return (
    <div className="tiny muted legal-links" style={style}>
      <a href={LEGAL.privacy} target="_blank" rel="noreferrer">Privacy Policy</a> · <a href={LEGAL.terms} target="_blank" rel="noreferrer">Terms of Service</a> · <a href={LEGAL.support} target="_blank" rel="noreferrer">Support</a>
    </div>
  );
}

function Field({ label, children }: { label: string; children: ReactNode }) {
  return <label className="auth-field"><span>{label}</span>{children}</label>;
}

function useBusy() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const run = async (fn: () => Promise<unknown>) => {
    setBusy(true); setError(null);
    try { await fn(); } catch (e) { setError(friendly(e)); } finally { setBusy(false); }
  };
  return { busy, error, setError, run };
}

const strong = (p: string) => p.length >= 8 && /[A-Za-z]/.test(p) && /\d/.test(p);

/** Sign in, create an account, or reset a password. */
export function AuthSheet() {
  const { sheet } = useAuth();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [name, setName] = useState('');
  const [sent, setSent] = useState<null | 'confirm' | 'reset'>(null);
  const { busy, error, setError, run } = useBusy();
  useEffect(() => {
    setError(null); setSent(null);
    // Never keep a typed password around once the sheet closes or switches mode.
    setPassword('');
    if (!sheet) setName('');
  }, [sheet, setError]);
  if (!sheet) return null;

  const title = sheet === 'signup' ? 'Create your account' : sheet === 'forgot' ? 'Reset your password' : 'Sign in to Karma';
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (sheet === 'signin') void run(() => signIn(email, password));
    else if (sheet === 'signup') {
      if (!strong(password)) { setError('Use at least 8 characters with letters and numbers.'); return; }
      void run(async () => { if (await signUp(email, password, name)) setSent('confirm'); });
    } else void run(async () => { await sendReset(email); setSent('reset'); });
  };

  return (
    <Modal title={title} onClose={closeAuth}>
      {sent ? (
        <div className="auth-done">
          <Mail size={34} />
          <h3>Check your email</h3>
          <p className="muted">
            {sent === 'confirm'
              ? <>We sent a confirmation link to <b>{email}</b>. Open it on this device to finish creating your account.</>
              : <>If <b>{email}</b> has a Karma account, a link to choose a new password is on its way.</>}
          </p>
          <button className="btn" onClick={() => { setSent(null); openAuth('signin'); }}>Back to sign in</button>
        </div>
      ) : (
        <form className="auth-form" onSubmit={submit}>
          <p className="muted auth-lead">
            {sheet === 'forgot' ? 'Enter the email you signed up with and we’ll send you a reset link.'
              : 'Your tasks, habits and goals stay in sync across iPhone, Mac and the web, and keep working offline.'}
          </p>
          {sheet !== 'forgot' && appleOnWeb && (
            <>
              <button type="button" className="btn apple-btn" disabled={busy} onClick={() => void run(signInWithApple)}>
                <Apple size={17} fill="currentColor" /> Continue with Apple
              </button>
              <div className="auth-or"><span>or</span></div>
            </>
          )}
          {sheet === 'signup' && (
            <Field label="Name"><input className="field" autoComplete="name" value={name} onChange={e => setName(e.target.value)} placeholder="What should we call you?" /></Field>
          )}
          <Field label="Email"><input className="field" type="email" required autoComplete="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="you@example.com" /></Field>
          {sheet !== 'forgot' && (
            <Field label="Password">
              <input className="field" type="password" required minLength={sheet === 'signup' ? 8 : 1}
                autoComplete={sheet === 'signup' ? 'new-password' : 'current-password'} value={password} onChange={e => setPassword(e.target.value)} />
            </Field>
          )}
          {sheet === 'signup' && <div className="tiny muted">At least 8 characters, with letters and numbers.</div>}
          {error && <div className="auth-error" role="alert"><AlertTriangle size={15} />{error}</div>}
          <button className="btn primary auth-submit" disabled={busy}>
            {busy ? 'Please wait…' : sheet === 'signup' ? 'Create account' : sheet === 'forgot' ? 'Send reset link' : 'Sign in'}
          </button>
          <div className="auth-switch">
            {sheet === 'signin' && <>
              <button type="button" className="link" onClick={() => openAuth('forgot')}>Forgot password?</button>
              <span>New here? <button type="button" className="link" onClick={() => openAuth('signup')}>Create an account</button></span>
            </>}
            {sheet !== 'signin' && <span>Have an account? <button type="button" className="link" onClick={() => openAuth('signin')}>Sign in</button></span>}
          </div>
          {sheet === 'signup' && <div className="tiny muted">By creating an account you agree to the <a href={LEGAL.terms} target="_blank" rel="noreferrer">Terms</a> and <a href={LEGAL.privacy} target="_blank" rel="noreferrer">Privacy Policy</a>.</div>}
        </form>
      )}
    </Modal>
  );
}

/** Shown after following a password-reset link. */
export function RecoverySheet() {
  const { recovery } = useAuth();
  const [pw, setPw] = useState('');
  const [pw2, setPw2] = useState('');
  const { busy, error, setError, run } = useBusy();
  if (!recovery) return null;
  return (
    <Modal title="Choose a new password" onClose={() => undefined}>
      <form className="auth-form" onSubmit={e => {
        e.preventDefault();
        if (!strong(pw)) { setError('Use at least 8 characters with letters and numbers.'); return; }
        if (pw !== pw2) { setError('The passwords don’t match.'); return; }
        void run(async () => { await setNewPassword(pw); toast('Password updated. You’re signed in.'); });
      }}>
        <Field label="New password"><input className="field" type="password" autoComplete="new-password" value={pw} onChange={e => setPw(e.target.value)} autoFocus /></Field>
        <Field label="Confirm new password"><input className="field" type="password" autoComplete="new-password" value={pw2} onChange={e => setPw2(e.target.value)} /></Field>
        {error && <div className="auth-error" role="alert"><AlertTriangle size={15} />{error}</div>}
        <button className="btn primary auth-submit" disabled={busy}>{busy ? 'Saving…' : 'Save password'}</button>
      </form>
    </Modal>
  );
}

/** First sign-in on a browser that already has data: add it to the account, or start clean. */
export function MergeDialog() {
  const { merge } = useSync();
  if (!merge) return null;
  const parts = [
    merge.tasks && `${merge.tasks} task${merge.tasks === 1 ? '' : 's'}`,
    merge.habits && `${merge.habits} habit${merge.habits === 1 ? '' : 's'}`,
    merge.lists && `${merge.lists} list${merge.lists === 1 ? '' : 's'}`,
    merge.goals && `${merge.goals} goal${merge.goals === 1 ? '' : 's'}`,
  ].filter(Boolean).join(', ');
  return (
    <Modal title="Data on this browser" onClose={() => resolveMerge(true)}>
      <div className="auth-form">
        <p>This browser has {parts || 'some data'} that isn’t in your account yet.</p>
        <button className="btn primary auth-submit" onClick={() => resolveMerge(true)}>Add it to my account</button>
        <button className="btn auth-submit" onClick={() => { if (confirm('Remove the data on this browser? Your account’s data is not affected.')) resolveMerge(false); }}>Don’t add it, remove it from this browser</button>
        <div className="tiny muted">Anything already in your account stays as it is either way.</div>
      </div>
    </Modal>
  );
}

const ago = (t: number | string | null) => {
  if (!t) return 'never';
  const s = Math.round((Date.now() - (typeof t === 'number' ? t : Date.parse(t))) / 1000);
  if (s < 45) return 'just now';
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  if (s < 86400) return `${Math.round(s / 3600)} h ago`;
  return new Date(t).toLocaleDateString(undefined, { day: 'numeric', month: 'short' });
};

/** Rail indicator: where your data is and whether it's up to date. */
export function CloudStatus() {
  const auth = useAuth();
  const sync = useSync();
  const [open, setOpen] = useState(false);
  const [, tick] = useState(0);
  useEffect(() => { const t = setInterval(() => tick(n => n + 1), 30_000); return () => clearInterval(t); }, []);
  useEffect(() => {
    if (!open) return;
    const close = (e: MouseEvent) => { if (!(e.target as HTMLElement).closest('.cloud-status')) setOpen(false); };
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [open]);

  const signedIn = !!auth.user;
  const st = signedIn ? sync.status : 'local';
  const meta = {
    local: { icon: <HardDrive size={17} />, label: 'Saved on this device', tone: '' },
    starting: { icon: <RefreshCw size={17} className="spin" />, label: 'Connecting…', tone: 'busy' },
    syncing: { icon: <RefreshCw size={17} className="spin" />, label: 'Syncing…', tone: 'busy' },
    synced: { icon: <Cloud size={17} />, label: 'Up to date', tone: 'ok' },
    offline: { icon: <CloudOff size={17} />, label: 'Offline', tone: 'warn' },
    error: { icon: <AlertTriangle size={17} />, label: 'Sync problem', tone: 'bad' },
  }[st];

  return (
    <div className="popover-wrap cloud-status">
      <button className={`rail-btn save-status ${meta.tone}`} aria-label={`${meta.label}. Sync details`} title={meta.label} onClick={() => setOpen(o => !o)}>
        {meta.icon}
        {signedIn && sync.pending > 0 && st !== 'syncing' && <i className="pending-dot" aria-hidden />}
      </button>
      {open && (
        <div className="popover cloud-pop" role="dialog" aria-label="Sync status">
          <div className={`cloud-pop-head ${meta.tone}`}>{meta.icon}<b>{meta.label}</b></div>
          {!signedIn ? (
            <>
              <p className="tiny muted">Your data is stored in this browser only. {cloudConfigured ? 'Sign in to keep it in sync with the iPhone and Mac apps.' : ''}</p>
              {cloudConfigured && <button className="btn sm primary" onClick={() => { setOpen(false); openAuth('signin'); }}>Sign in or create account</button>}
            </>
          ) : (
            <>
              <div className="tiny muted">{auth.user?.email}</div>
              <div className="tiny">Last synced {ago(sync.lastSynced)}</div>
              {sync.pending > 0 && <div className="tiny">{sync.pending} change{sync.pending === 1 ? '' : 's'} waiting to upload</div>}
              {st === 'offline' && <div className="tiny muted">You can keep working. Changes upload automatically when you’re back online.</div>}
              {sync.error && <div className="tiny" style={{ color: 'var(--danger)' }}>{sync.error}</div>}
              <button className="btn sm" onClick={() => syncNow()} disabled={st === 'syncing'}><RefreshCw size={13} /> Sync now</button>
            </>
          )}
        </div>
      )}
    </div>
  );
}

const platformIcon = (p: Device['platform']) => p === 'ios' ? <Smartphone size={16} /> : p === 'macos' ? <Laptop size={16} /> : <Monitor size={16} />;

/** Settings › Account. */
export function AccountPane({ localName, setLocalName }: { localName: string; setLocalName: (v: string) => void }) {
  const auth = useAuth();
  const sync = useSync();
  const user = auth.user;
  const [devices, setDevices] = useState<Device[] | null>(null);
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [pw, setPw] = useState('');
  const [deleting, setDeleting] = useState(false);
  const [confirmText, setConfirmText] = useState('');
  const { busy, error, run } = useBusy();

  useEffect(() => { setName(auth.profile?.display_name ?? ''); }, [auth.profile?.display_name]);
  useEffect(() => {
    if (!user) return;
    void loadProfile();
    listDevices().then(setDevices).catch(() => setDevices([]));
  }, [user]);

  if (!cloudConfigured || !auth.ready || !user) {
    return (
      <>
        <div className="set-group">
          <div className="set-row">
            <div className="avatar">{(localName || 'K')[0].toUpperCase()}</div>
            <div className="t"><input className="field" value={localName} placeholder="Your name" onChange={e => setLocalName(e.target.value)} aria-label="Your name" /></div>
          </div>
        </div>
        {cloudConfigured ? (
          <div className="set-group account-cta">
            <div className="set-row">
              <ShieldCheck size={22} style={{ color: 'var(--accent)', flex: 'none' }} />
              <div className="t">Sync across your devices<small>Sign in to use Karma on iPhone, Mac and the web with the same data. Works offline too.</small></div>
            </div>
            <div className="set-row" style={{ gap: 8 }}>
              <button className="btn primary sm" onClick={() => openAuth('signup')} disabled={!auth.ready}>Create account</button>
              <button className="btn sm" onClick={() => openAuth('signin')} disabled={!auth.ready}>Sign in</button>
            </div>
          </div>
        ) : null}
        <div className="set-foot">Without an account your data lives in this browser only. Use Data › Export to back it up.</div>
        <LegalLinks style={{ padding: '0 4px' }} />
      </>
    );
  }

  const provider = (user.app_metadata?.provider as string | undefined) ?? 'email';
  const viaApple = provider === 'apple';
  const others = (devices ?? []).filter(d => d.device_id !== thisDevice());

  return (
    <>
      <div className="set-group">
        <div className="set-row">
          <div className="avatar">{(name || user.email || 'K')[0].toUpperCase()}</div>
          <div className="t">
            <input className="field" value={name} placeholder="Your name" aria-label="Your name" onChange={e => setName(e.target.value)}
              onBlur={() => { if (name !== (auth.profile?.display_name ?? '')) void run(async () => { await updateName(name); setLocalName(name); toast('Name saved'); }); }} />
          </div>
        </div>
        <div className="set-row"><div className="t">Email<small>{user.email}{viaApple ? ' · Signed in with Apple' : ''}</small></div></div>
        <div className="set-row">
          <div className="t">Sync<small>{sync.status === 'synced' ? `Up to date · ${ago(sync.lastSynced)}` : sync.status === 'offline' ? 'Offline: changes will upload when you’re back online' : sync.status === 'error' ? (sync.error ?? 'Problem syncing') : 'Syncing…'}</small></div>
          <button className="btn sm" onClick={() => syncNow()}><RefreshCw size={13} /> Sync now</button>
        </div>
        {auth.profile?.plan === 'pro' && <div className="set-row"><div className="t">Plan<small>Karma Pro</small></div></div>}
      </div>

      {!viaApple && (
        <div className="set-group">
          <div className="set-row">
            <div className="t">Change email<small>We’ll send a confirmation link to both addresses</small></div>
            <input className="field" style={{ width: 200 }} type="email" placeholder="new@email.com" value={email} onChange={e => setEmail(e.target.value)} aria-label="New email" />
            <button className="btn sm" disabled={busy || !email.includes('@')} onClick={() => void run(async () => { await changeEmail(email); setEmail(''); toast('Check your email to confirm the change'); })}>Change</button>
          </div>
          <div className="set-row">
            <div className="t">Change password<small>At least 8 characters with letters and numbers</small></div>
            <input className="field" style={{ width: 200 }} type="password" autoComplete="new-password" placeholder="New password" value={pw} onChange={e => setPw(e.target.value)} aria-label="New password" />
            <button className="btn sm" disabled={busy || !strong(pw)} onClick={() => void run(async () => { await setNewPassword(pw); setPw(''); toast('Password changed'); })}><KeyRound size={13} /> Save</button>
          </div>
        </div>
      )}

      <h3 className="set-head">Devices</h3>
      <div className="set-group">
        {devices === null && <div className="set-row"><div className="t muted">Loading…</div></div>}
        {(devices ?? []).map(d => (
          <div className="set-row" key={d.device_id}>
            <span style={{ color: 'var(--ink2)', display: 'grid' }}>{platformIcon(d.platform)}</span>
            <div className="t">{d.name || d.platform}{d.device_id === thisDevice() && <b className="tiny" style={{ color: 'var(--accent)' }}> · This browser</b>}
              <small>{d.platform === 'ios' ? 'iPhone / iPad' : d.platform === 'macos' ? 'Mac' : 'Web'}{d.app_version ? ` · v${d.app_version}` : ''} · active {ago(d.last_seen_at)}</small></div>
            {d.device_id !== thisDevice() && (
              <button className="btn sm" onClick={() => void run(async () => { await signOutDevice(d.device_id); setDevices(ds => (ds ?? []).filter(x => x.device_id !== d.device_id)); toast(`Signed out ${d.name || 'device'}`); })}>Sign out</button>
            )}
          </div>
        ))}
      </div>
      <div className="set-group">
        <div className="set-row"><div className="t">Sign out of this browser<small>Your data stays in your account. This browser is cleared.</small></div>
          <button className="btn sm" onClick={() => { if (confirm('Sign out? Your data stays in your account and this browser will be cleared.')) void run(() => signOut('local')); }}><LogOut size={13} /> Sign out</button></div>
        {others.length > 0 && <div className="set-row"><div className="t">Sign out everywhere else<small>Ends the session on your {others.length} other device{others.length === 1 ? '' : 's'}</small></div>
          <button className="btn sm" onClick={() => void run(async () => { await signOut('others'); setDevices(ds => (ds ?? []).filter(x => x.device_id === thisDevice())); toast('Signed out of your other devices'); })}>Sign out others</button></div>}
      </div>
      {error && <div className="auth-error" role="alert"><AlertTriangle size={15} />{error}</div>}

      <h3 className="set-head">Privacy</h3>
      <div className="set-group">
        <div className="set-row"><div className="t">Download your data<small>Settings › Data › Export saves everything as a JSON file</small></div></div>
        <div className="set-row"><div className="t">Delete account<small>Permanently deletes your account and all of its data on every device</small></div>
          <button className="btn sm danger" onClick={() => { setDeleting(true); setConfirmText(''); }}><Trash2 size={13} /> Delete…</button></div>
      </div>
      <LegalLinks style={{ padding: '0 4px 18px' }} />

      {deleting && (
        <Modal title="Delete your account?" onClose={() => setDeleting(false)}>
          <div className="auth-form">
            <p>This permanently deletes your Karma account and everything in it: tasks, habits, check-ins, focus history, Manifest goals and settings, on every device. {viaApple ? 'Karma’s access to your Apple ID is also revoked. ' : ''}It can’t be undone.</p>
            <p className="tiny muted">Want a copy first? Use Settings › Data › Export before deleting.</p>
            <Field label='Type DELETE to confirm'><input className="field" value={confirmText} onChange={e => setConfirmText(e.target.value)} autoComplete="off" /></Field>
            {error && <div className="auth-error" role="alert"><AlertTriangle size={15} />{error}</div>}
            <button className="btn primary auth-submit danger-fill" disabled={busy || confirmText.trim().toUpperCase() !== 'DELETE'}
              onClick={() => void run(async () => { await deleteAccount(); setDeleting(false); toast('Your account was deleted'); })}>
              {busy ? 'Deleting…' : 'Delete my account'}
            </button>
          </div>
        </Modal>
      )}
    </>
  );
}
