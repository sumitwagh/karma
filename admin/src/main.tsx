import { StrictMode, useEffect, useState, type FormEvent } from 'react';
import { createRoot } from 'react-dom/client';
import type { Session } from '@supabase/supabase-js';
import { Activity, AlertTriangle, ClipboardList, LayoutDashboard, LogOut, ShieldAlert, Users as UsersIcon } from 'lucide-react';
import { api, configured, sb, type Role } from './api';
import { AuditPage, Dashboard, ErrorsPage, HealthPage, UserDrawer, Users } from './pages';
import { ErrorBox, Loading } from './ui';
import './admin.css';

type Page = 'overview' | 'users' | 'health' | 'errors' | 'audit';
const NAV: { id: Page; label: string; icon: typeof Activity }[] = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard },
  { id: 'users', label: 'Users', icon: UsersIcon },
  { id: 'health', label: 'Sync & health', icon: Activity },
  { id: 'errors', label: 'Error logs', icon: AlertTriangle },
  { id: 'audit', label: 'Audit log', icon: ClipboardList },
];

const readPage = (): Page => {
  const p = location.hash.replace(/^#\/?/, '') as Page;
  return NAV.some(n => n.id === p) ? p : 'overview';
};

function SignIn() {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true); setError(null);
    const { error } = await sb.auth.signInWithPassword({ email: email.trim(), password });
    if (error) setError(/Invalid login/i.test(error.message) ? 'That email and password don’t match.' : error.message);
    setBusy(false);
  };
  return (
    <div className="center">
      <form className="login card" onSubmit={submit}>
        <img src="/favicon.svg" alt="" width={56} height={56} />
        <h1>Karma Admin</h1>
        <p className="muted">Staff only. Sign in with your Karma account; access requires the admin or support role.</p>
        <label>Email<input className="field" type="email" autoComplete="username" required value={email} onChange={e => setEmail(e.target.value)} /></label>
        <label>Password<input className="field" type="password" autoComplete="current-password" required value={password} onChange={e => setPassword(e.target.value)} /></label>
        {error && <ErrorBox error={error} />}
        <button className="btn primary" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
      </form>
    </div>
  );
}

function App() {
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [me, setMe] = useState<{ role: Role; display_name: string } | null | undefined>(undefined);
  const [page, setPage] = useState<Page>(readPage);
  const [userId, setUserId] = useState<string | null>(null);

  useEffect(() => {
    void sb.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = sb.auth.onAuthStateChange((_e, s) => setSession(s));
    const onHash = () => setPage(readPage());
    addEventListener('hashchange', onHash);
    return () => { data.subscription.unsubscribe(); removeEventListener('hashchange', onHash); };
  }, []);

  useEffect(() => {
    if (!session) { setMe(session === null ? null : undefined); return; }
    setMe(undefined);
    void api.whoami().then(setMe).catch(() => setMe(null));
  }, [session]);

  if (!configured) return <div className="center"><ErrorBox error="This portal isn’t configured: set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY." /></div>;
  if (session === undefined) return <div className="center"><Loading /></div>;
  if (!session) return <SignIn />;
  if (me === undefined) return <div className="center"><Loading label="Checking access…" /></div>;
  if (!me || (me.role !== 'admin' && me.role !== 'support')) {
    return (
      <div className="center">
        <div className="login card">
          <ShieldAlert size={40} color="var(--danger)" />
          <h1>No access</h1>
          <p className="muted">{session.user.email} isn’t a Karma staff account. Ask an admin to give you the admin or support role.</p>
          <button className="btn" onClick={() => void sb.auth.signOut()}>Sign out</button>
        </div>
      </div>
    );
  }

  const go = (p: Page) => { location.hash = `/${p}`; setPage(p); };
  return (
    <div className="shell">
      <nav className="side" aria-label="Admin sections">
        <div className="brand"><img src="/favicon.svg" alt="" width={30} height={30} /><b>Karma Admin</b></div>
        {NAV.map(n => (
          <button key={n.id} className={`nav ${page === n.id ? 'on' : ''}`} aria-current={page === n.id} onClick={() => go(n.id)}><n.icon size={17} />{n.label}</button>
        ))}
        <div className="grow" />
        <div className="me"><b>{me.display_name || session.user.email}</b><span className="muted">{me.role}</span></div>
        <button className="nav" onClick={() => void sb.auth.signOut()}><LogOut size={17} />Sign out</button>
      </nav>
      <main className="main">
        {page === 'overview' && <Dashboard />}
        {page === 'users' && <Users role={me.role} openUser={setUserId} />}
        {page === 'health' && <HealthPage />}
        {page === 'errors' && <ErrorsPage />}
        {page === 'audit' && <AuditPage />}
      </main>
      {userId && <UserDrawer id={userId} role={me.role} onClose={() => setUserId(null)} />}
    </div>
  );
}

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);
