import { useCallback, useEffect, useState } from 'react';
import { Ban, LogOut, RefreshCw, Search, ShieldCheck, Trash2, X } from 'lucide-react';
import { api, ago, fmtBytes, fmtDate, fmtNum, type AuditRow, type ErrorRow, type Health, type Overview, type Plan, type Role, type UserDetail, type UserRow } from './api';
import { Badge, BreakdownBars, Card, Empty, ErrorBox, Loading, Pager, Stat, TrendChart } from './ui';

function useLoad<T>(fn: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    let live = true;
    setError(null);
    fn().then(d => { if (live) setData(d); }).catch(e => { if (live) setError(e instanceof Error ? e.message : String(e)); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, tick]);
  return { data, error, reload: useCallback(() => setTick(t => t + 1), []) };
}

const pct = (a: number, b: number) => (b ? `${Math.round((a / b) * 100)}%` : '—');

// ——— Dashboard ———

export function Dashboard() {
  const { data: o, error, reload } = useLoad<Overview>(api.overview, []);
  if (error) return <ErrorBox error={error} />;
  if (!o) return <Loading />;
  return (
    <div className="stack">
      <div className="page-head"><h1>Overview</h1><button className="btn sm" onClick={reload}><RefreshCw size={14} /> Refresh</button></div>
      <div className="stats">
        <Stat label="Registered users" value={fmtNum(o.users_total)} sub={`+${fmtNum(o.users_new_7d)} this week · +${fmtNum(o.users_new_30d)} in 30 days`} />
        <Stat label="Active today" value={fmtNum(o.active_1d)} sub={`${pct(o.active_1d, o.users_total)} of users`} />
        <Stat label="Active, last 7 days" value={fmtNum(o.active_7d)} sub={`${pct(o.active_7d, o.users_total)} of users`} />
        <Stat label="Active, last 30 days" value={fmtNum(o.active_30d)} sub={`${pct(o.active_30d, o.users_total)} of users`} />
        <Stat label="Synced items" value={fmtNum(o.records_total)} sub={`${fmtNum(o.changes_24h)} changed in 24 h`} />
        <Stat label="Client errors, 24 h" value={fmtNum(o.errors_24h)} tone={o.errors_24h > 0 ? 'warn' : 'good'} sub={o.users_suspended ? `${o.users_suspended} suspended account${o.users_suspended === 1 ? '' : 's'}` : 'No suspended accounts'} />
      </div>
      <div className="grid2">
        <Card title="Daily active users · 30 days"><TrendChart data={o.active_series_30d as unknown as Record<string, unknown>[]} x="day" y="n" unit="active users" /></Card>
        <Card title="New sign-ups · 30 days"><TrendChart data={o.signups_30d as unknown as Record<string, unknown>[]} x="day" y="n" unit="sign-ups" /></Card>
      </div>
      <div className="grid3">
        <Card title="Devices active in 30 days"><BreakdownBars data={o.devices} unit="devices" /></Card>
        <Card title="Sign-in method"><BreakdownBars data={o.providers} unit="users" /></Card>
        <Card title="Plans"><BreakdownBars data={o.plans} unit="users" /></Card>
      </div>
      <Card title="Synced items by type"><BreakdownBars data={o.records_by_entity} unit="items" /></Card>
    </div>
  );
}

// ——— Users ———

export function Users({ role, openUser }: { role: Role; openUser: (id: string) => void }) {
  const [q, setQ] = useState('');
  const [search, setSearch] = useState('');
  const [offset, setOffset] = useState(0);
  const limit = 50;
  const { data, error, reload } = useLoad<UserRow[]>(() => api.users(search, limit, offset), [search, offset]);
  useEffect(() => { const t = setTimeout(() => { setSearch(q.trim()); setOffset(0); }, 300); return () => clearTimeout(t); }, [q]);
  useEffect(() => { const r = () => reload(); addEventListener('karma:user-changed', r); return () => removeEventListener('karma:user-changed', r); }, [reload]);
  const total = data?.[0]?.total ?? 0;
  return (
    <div className="stack">
      <div className="page-head"><h1>Users</h1><span className="muted">{role === 'support' ? 'Read-only (support role)' : ''}</span></div>
      <div className="search"><Search size={16} /><input value={q} onChange={e => setQ(e.target.value)} placeholder="Search by email, name or user ID" aria-label="Search users" /></div>
      {error && <ErrorBox error={error} />}
      {!data && !error && <Loading />}
      {data && (data.length === 0 ? <Empty>No users match.</Empty> : (
        <div className="table-wrap">
          <table>
            <thead><tr><th>User</th><th>Sign-in</th><th>Role</th><th>Plan</th><th>Items</th><th>Devices</th><th>Last active</th><th>Joined</th></tr></thead>
            <tbody>
              {data.map(u => (
                <tr key={u.id} tabIndex={0} onClick={() => openUser(u.id)} onKeyDown={e => { if (e.key === 'Enter') openUser(u.id); }}>
                  <td><div className="cell-user"><b>{u.display_name || '—'}</b><span className="muted">{u.email}</span></div>{u.suspended && <Badge tone="bad">Suspended</Badge>}</td>
                  <td>{u.provider}</td>
                  <td>{u.role === 'user' ? <span className="muted">user</span> : <Badge tone="accent">{u.role}</Badge>}</td>
                  <td>{u.plan === 'pro' ? <Badge tone="good">pro</Badge> : <span className="muted">free</span>}</td>
                  <td className="num">{fmtNum(u.records)}</td>
                  <td className="num">{u.devices}</td>
                  <td>{ago(u.last_seen_at)}</td>
                  <td>{new Date(u.created_at).toLocaleDateString()}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      ))}
      <Pager offset={offset} limit={limit} total={total} onChange={setOffset} />
    </div>
  );
}

export function UserDrawer({ id, role, onClose }: { id: string; role: Role; onClose: () => void }) {
  const { data, error, reload } = useLoad<UserDetail>(() => api.user(id), [id]);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [name, setName] = useState('');
  const [reason, setReason] = useState('');
  const [confirmDelete, setConfirmDelete] = useState('');
  const isAdmin = role === 'admin';
  const u = data?.user;
  useEffect(() => { setName(u?.display_name ?? ''); }, [u?.display_name]);
  useEffect(() => { const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); }; addEventListener('keydown', esc); return () => removeEventListener('keydown', esc); }, [onClose]);

  const act = async (label: string, fn: () => Promise<void>) => {
    setBusy(true); setErr(null); setMsg(null);
    try { await fn(); setMsg(label); reload(); dispatchEvent(new Event('karma:user-changed')); }
    catch (e) { setErr(e instanceof Error ? e.message : String(e)); }
    finally { setBusy(false); }
  };

  return (
    <div className="drawer-back" onMouseDown={e => { if (e.target === e.currentTarget) onClose(); }}>
      <aside className="drawer" role="dialog" aria-label="User details">
        <header className="drawer-head">
          <h2>{u?.display_name || u?.email || 'User'}</h2>
          <button className="icon-btn" onClick={onClose} aria-label="Close"><X size={18} /></button>
        </header>
        {error && <ErrorBox error={error} />}
        {!data && !error && <Loading />}
        {u === null && <Empty>This user no longer exists.</Empty>}
        {u && data && (
          <div className="stack">
            <div className="kv">
              <span>Email</span><b>{u.email}</b>
              <span>User ID</span><code>{u.id}</code>
              <span>Sign-in</span><b>{u.provider}{u.email_confirmed_at ? '' : ' · email not confirmed'}</b>
              <span>Joined</span><b>{fmtDate(u.created_at)}</b>
              <span>Last sign-in</span><b>{fmtDate(u.last_sign_in_at)}</b>
              <span>Last active</span><b>{ago(u.last_seen_at)}</b>
              <span>Status</span><b>{u.suspended ? <Badge tone="bad">Suspended{u.suspended_reason ? `: ${u.suspended_reason}` : ''}</Badge> : <Badge tone="good">Active</Badge>}</b>
            </div>

            {msg && <div className="ok-box" role="status">{msg}</div>}
            {err && <ErrorBox error={err} />}

            <Card title="Profile & access">
              <div className="form-row">
                <label>Name<input className="field" value={name} disabled={!isAdmin || busy} onChange={e => setName(e.target.value)} /></label>
                <button className="btn sm" disabled={!isAdmin || busy || name === u.display_name} onClick={() => act('Name updated', () => api.updateUser(u.id, { display_name: name }))}>Save</button>
              </div>
              <div className="form-row">
                <label>Role
                  <select className="field" value={u.role} disabled={!isAdmin || busy} onChange={e => act('Role updated', () => api.updateUser(u.id, { role: e.target.value as Role }))}>
                    <option value="user">User</option><option value="support">Support (read-only portal)</option><option value="admin">Admin</option>
                  </select>
                </label>
                <label>Plan
                  <select className="field" value={u.plan} disabled={!isAdmin || busy} onChange={e => act('Plan updated', () => api.updateUser(u.id, { plan: e.target.value as Plan }))}>
                    <option value="free">Free</option><option value="pro">Pro</option>
                  </select>
                </label>
              </div>
              {!isAdmin && <p className="muted small">Only admins can change accounts.</p>}
            </Card>

            <Card title={`Devices (${data.devices.length})`}>
              {data.devices.length === 0 ? <Empty>No devices yet</Empty> : (
                <ul className="list">
                  {data.devices.map(d => <li key={d.device_id}><b>{d.name || d.platform}</b><span className="muted">{d.platform}{d.app_version ? ` · v${d.app_version}` : ''} · active {ago(d.last_seen_at)}</span></li>)}
                </ul>
              )}
            </Card>

            <Card title="Synced items"><BreakdownBars data={data.records} unit="items" /></Card>

            <Card title="Pictures & covers"><MediaUsage id={u.id} /></Card>

            <Card title="Activity · 30 days">
              {data.activity.length === 0 ? <Empty>No activity recorded</Empty> : (
                <div className="table-wrap"><table>
                  <thead><tr><th>Day</th><th>Platform</th><th>Opens</th><th>Uploads</th><th>Changes</th><th>Conflicts</th></tr></thead>
                  <tbody>{data.activity.map(a => <tr key={a.day + a.platform}><td>{a.day}</td><td>{a.platform}</td><td className="num">{a.opens}</td><td className="num">{a.pushes}</td><td className="num">{a.changes}</td><td className="num">{a.conflicts}</td></tr>)}</tbody>
                </table></div>
              )}
            </Card>

            {data.errors.length > 0 && (
              <Card title="Recent errors">
                <ul className="list">{data.errors.map(e => <li key={e.id}><b>{e.kind} · {e.platform}</b><span className="muted">{fmtDate(e.created_at)}</span><code className="wrap">{e.message}</code></li>)}</ul>
              </Card>
            )}

            {isAdmin && (
              <Card title="Account actions" className="danger-zone">
                {u.suspended ? (
                  <button className="btn" disabled={busy} onClick={() => act('Account reactivated', () => api.setSuspended(u.id, false, null))}><ShieldCheck size={15} /> Reactivate account</button>
                ) : (
                  <div className="form-row">
                    <label>Reason (shown in the audit log)<input className="field" value={reason} onChange={e => setReason(e.target.value)} placeholder="e.g. Abuse report #123" /></label>
                    <button className="btn danger" disabled={busy} onClick={() => { if (confirm(`Suspend ${u.email}? They are signed out everywhere and can't sign in until reactivated.`)) void act('Account suspended', () => api.setSuspended(u.id, true, reason || null)); }}><Ban size={15} /> Suspend</button>
                  </div>
                )}
                <button className="btn" disabled={busy} onClick={() => { if (confirm(`Sign ${u.email} out of every device?`)) void act('Signed out of all devices', () => api.signOutUser(u.id)); }}><LogOut size={15} /> Sign out everywhere</button>
                <div className="form-row">
                  <label>Type the email to delete this account permanently<input className="field" value={confirmDelete} onChange={e => setConfirmDelete(e.target.value)} placeholder={u.email} /></label>
                  <button className="btn danger-fill" disabled={busy || confirmDelete.trim().toLowerCase() !== u.email.toLowerCase()}
                    onClick={() => act('Account deleted', async () => { await api.deleteUser(u.id); onClose(); })}><Trash2 size={15} /> Delete</button>
                </div>
              </Card>
            )}
          </div>
        )}
      </aside>
    </div>
  );
}

// ——— Sync & health ———

export function HealthPage() {
  const { data: h, error, reload } = useLoad<Health>(api.health, []);
  if (error) return <ErrorBox error={error} />;
  if (!h) return <Loading />;
  const conflicts = h.pushes_14d.reduce((s, d) => s + Number(d.conflicts), 0);
  const changes = h.pushes_14d.reduce((s, d) => s + Number(d.changes), 0);
  return (
    <div className="stack">
      <div className="page-head"><h1>Sync & health</h1><button className="btn sm" onClick={reload}><RefreshCw size={14} /> Refresh</button></div>
      <div className="stats">
        <Stat label="Realtime" value={h.realtime_enabled ? 'On' : 'Off'} tone={h.realtime_enabled ? 'good' : 'bad'} sub="Live updates to signed-in devices" />
        <Stat label="Database size" value={fmtBytes(h.database_bytes)} sub={`Synced items table ${fmtBytes(h.records_bytes)} · free plan limit 500 MB`} tone={h.database_bytes > 400 * 1048576 ? 'warn' : undefined} />
        <Stat label="Stored rows" value={fmtNum(h.records_rows)} sub={`${fmtNum(h.tombstones)} deletion markers (purged after 90 days)`} />
        <Stat label="Conflicts, 14 days" value={fmtNum(conflicts)} sub={`${pct(conflicts, changes)} of ${fmtNum(changes)} changes · resolved automatically`} />
        <Stat label="Stale devices" value={fmtNum(h.stale_devices)} sub="Not seen for 30+ days" />
      </div>
      <div className="grid2">
        <Card title="Changes synced · last 24 hours"><TrendChart data={h.changes_by_hour as unknown as Record<string, unknown>[]} x="hour" y="n" unit="changes" hourly /></Card>
        <Card title="Uploads per day · 14 days"><TrendChart data={h.pushes_14d.map(d => ({ day: d.day, n: Number(d.pushes) }))} x="day" y="n" unit="uploads" /></Card>
      </div>
      <Card title="Errors by kind · 7 days"><BreakdownBars data={h.errors_by_kind_7d} unit="errors" /></Card>
    </div>
  );
}

// ——— Errors ———

export function ErrorsPage() {
  const [platform, setPlatform] = useState<string>('');
  const [kind, setKind] = useState<string>('');
  const [offset, setOffset] = useState(0);
  const [open, setOpen] = useState<number | null>(null);
  const limit = 100;
  const { data, error } = useLoad<ErrorRow[]>(() => api.errors(platform || null, kind || null, limit, offset), [platform, kind, offset]);
  return (
    <div className="stack">
      <div className="page-head"><h1>Error logs</h1></div>
      <div className="filters">
        <select className="field" value={platform} onChange={e => { setPlatform(e.target.value); setOffset(0); }} aria-label="Platform">
          <option value="">All platforms</option><option value="ios">iPhone / iPad</option><option value="macos">Mac</option><option value="web">Web</option>
        </select>
        <select className="field" value={kind} onChange={e => { setKind(e.target.value); setOffset(0); }} aria-label="Kind">
          <option value="">All kinds</option><option value="sync">Sync</option><option value="auth">Auth</option><option value="error">Error</option><option value="crash">Crash</option>
        </select>
      </div>
      {error && <ErrorBox error={error} />}
      {!data && !error && <Loading />}
      {data && (data.length === 0 ? <Empty>No errors reported. 🎉</Empty> : (
        <div className="table-wrap"><table>
          <thead><tr><th>When</th><th>Kind</th><th>Platform</th><th>Version</th><th>User</th><th>Message</th></tr></thead>
          <tbody>{data.map(e => (
            <tr key={e.id} onClick={() => setOpen(open === e.id ? null : e.id)} tabIndex={0}>
              <td>{fmtDate(e.created_at)}</td><td><Badge tone={e.kind === 'crash' ? 'bad' : 'warn'}>{e.kind}</Badge></td><td>{e.platform}</td><td>{e.app_version}</td>
              <td className="muted">{e.email ?? '—'}</td>
              <td className={open === e.id ? 'wrap' : 'truncate'}>{e.message}{open === e.id && Object.keys(e.context ?? {}).length > 0 && <pre>{JSON.stringify(e.context, null, 2)}</pre>}</td>
            </tr>
          ))}</tbody>
        </table></div>
      ))}
      <Pager offset={offset} limit={limit} total={data?.[0]?.total ?? 0} onChange={setOffset} />
    </div>
  );
}

// ——— Audit log ———

export function AuditPage() {
  const { data, error } = useLoad<AuditRow[]>(() => api.audit(200), []);
  return (
    <div className="stack">
      <div className="page-head"><h1>Audit log</h1><span className="muted">Every admin action and self-service account deletion</span></div>
      {error && <ErrorBox error={error} />}
      {!data && !error && <Loading />}
      {data && (data.length === 0 ? <Empty>Nothing yet.</Empty> : (
        <div className="table-wrap"><table>
          <thead><tr><th>When</th><th>By</th><th>Action</th><th>Account</th><th>Details</th></tr></thead>
          <tbody>{data.map(a => (
            <tr key={a.id}><td>{fmtDate(a.created_at)}</td><td>{a.admin_email ?? <span className="muted">user</span>}</td><td><Badge tone={/delete|suspend/.test(a.action) ? 'bad' : 'neutral'}>{a.action.replace(/_/g, ' ')}</Badge></td>
              <td className="muted">{a.target_email ?? (a.target_id ? a.target_id.slice(0, 8) : '—')}</td><td><code className="wrap">{Object.keys(a.details ?? {}).length ? JSON.stringify(a.details) : ''}</code></td></tr>
          ))}</tbody>
        </table></div>
      ))}
    </div>
  );
}

/** Files the user has in Storage (vision board pictures, book covers). */
function MediaUsage({ id }: { id: string }) {
  const [usage, setUsage] = useState<{ files: number; bytes: number } | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let live = true;
    api.mediaUsage(id).then(u => { if (live) setUsage(u); }).catch(() => { if (live) setFailed(true); });
    return () => { live = false; };
  }, [id]);
  if (failed) return <Empty>Couldn’t load storage use</Empty>;
  if (!usage) return <Loading />;
  return <p className="muted">{fmtNum(usage.files)} file{usage.files === 1 ? '' : 's'} · {fmtBytes(usage.bytes)}</p>;
}
