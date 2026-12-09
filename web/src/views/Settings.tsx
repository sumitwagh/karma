import { useRef, useState } from 'react';
import { BarChart3, Bell, CheckSquare, Database, Info, Leaf, Lock, Paintbrush, Timer, User, Sun, Moon, MonitorSmartphone } from 'lucide-react';
import { disableLock, enableLock, lock, useVault } from '../lib/vault';
import { actions, useDB } from '../lib/store';
import { play } from '../lib/sound';
import { celebrate, toast } from '../lib/feedback';
import { MILESTONES } from '../lib/habits';
import { KarmaAppIcon, Segmented, Stepper, Switch } from '../components/ui';
import { StatsView } from './Stats';

type Pane = 'account' | 'stats' | 'appearance' | 'sounds' | 'tasks' | 'habits' | 'manifest' | 'focus' | 'data' | 'about';
const PANES: { id: Pane; name: string; icon: typeof User; color: string }[] = [
  { id: 'account', name: 'Account', icon: User, color: '#4772FA' },
  { id: 'stats', name: 'Statistics', icon: BarChart3, color: '#8B5CF6' },
  { id: 'appearance', name: 'Appearance', icon: Paintbrush, color: '#EC4899' },
  { id: 'sounds', name: 'Sounds & Badges', icon: Bell, color: '#E5484D' },
  { id: 'tasks', name: 'Tasks', icon: CheckSquare, color: '#4772FA' },
  { id: 'habits', name: 'Habits', icon: Leaf, color: '#22A35A' },
  { id: 'manifest', name: 'Manifest & Privacy', icon: Lock, color: '#8B5CF6' },
  { id: 'focus', name: 'Focus', icon: Timer, color: '#F2711C' },
  { id: 'data', name: 'Data', icon: Database, color: '#64748B' },
  { id: 'about', name: 'About Karma', icon: Info, color: '#F97316' },
];

import { MEANING, SHLOKA, TAGLINE } from '../lib/brand';

function Row({ title, sub, children }: { title: string; sub?: string; children?: React.ReactNode }) {
  return <div className="set-row"><div className="t">{title}{sub && <small>{sub}</small>}</div>{children}</div>;
}

export function SettingsView() {
  const s = useDB(d => d.settings);
  const [pane, setPane] = useState<Pane>('account');
  const file = useRef<HTMLInputElement>(null);
  const [notif, setNotif] = useState(typeof Notification !== 'undefined' ? Notification.permission : 'unsupported');

  const body = () => {
    switch (pane) {
      case 'account': return (
        <>
          <div className="set-group">
            <div className="set-row">
              <div style={{ width: 48, height: 48, borderRadius: 24, background: 'linear-gradient(135deg, #4772FA, #8B5CF6)', color: 'white', display: 'grid', placeItems: 'center', fontWeight: 700, fontSize: 20, flex: 'none' }}>
                {(s.name || 'K')[0].toUpperCase()}
              </div>
              <div className="t"><input className="field" value={s.name} placeholder="Your name" onChange={e => actions.setSettings({ name: e.target.value })} aria-label="Your name" /></div>
            </div>
          </div>
          <div className="set-foot">Your data lives in this browser only. Use Data › Export to back it up or move it to another browser.</div>
        </>
      );
      case 'stats': return <StatsView embedded />;
      case 'appearance': return (
        <div className="set-group">
          <Row title="Theme">
            <Segmented value={s.theme} onChange={v => actions.setSettings({ theme: v })}
              options={[{ value: 'system', label: 'System' }, { value: 'light', label: 'Light' }, { value: 'dark', label: 'Dark' }]} />
          </Row>
          <Row title="Week starts on">
            <Segmented value={String(s.weekStartsOn)} onChange={v => actions.setSettings({ weekStartsOn: Number(v) as 0 | 1 })}
              options={[{ value: '1', label: 'Monday' }, { value: '0', label: 'Sunday' }]} />
          </Row>
        </div>
      );
      case 'sounds': return (
        <>
          <div className="set-group">
            <Row title="Sound effects" sub="Soft tones when you complete tasks and habits"><Switch label="Sound effects" checked={s.sound} onChange={v => { actions.setSettings({ sound: v }); if (v) play('check', true); }} /></Row>
            <Row title="Celebrations" sub="Sparkles for streaks, goals and finished sessions"><Switch label="Celebrations" checked={s.celebrations} onChange={v => actions.setSettings({ celebrations: v })} /></Row>
            <Row title="Preview">
              <div className="row">
                {(['check', 'success', 'chime'] as const).map(x => <button key={x} className="btn sm" disabled={!s.sound} style={{ opacity: s.sound ? 1 : 0.4 }} onClick={() => play(x)}>{x[0].toUpperCase() + x.slice(1)}</button>)}
              </div>
            </Row>
          </div>
          <div className="set-group">
            <Row title="App icon badge" sub="When Karma is installed as an app: open tasks due today plus overdue"><Switch label="App icon badge" checked={s.badge} onChange={v => actions.setSettings({ badge: v })} /></Row>
            <Row title="Browser notifications" sub={notif === 'granted' ? 'On: you’ll hear when a focus session ends' : notif === 'denied' ? 'Blocked in your browser settings' : 'For focus timer alerts while Karma is in the background'}>
              {notif === 'default' && <button className="btn sm" onClick={async () => setNotif(await Notification.requestPermission())}>Allow</button>}
            </Row>
          </div>
          <button className="btn sm" onClick={() => celebrate({ title: 'Like this', message: 'A gentle nudge, not a scoreboard.', emoji: '✨', big: false })}>Try a celebration</button>
        </>
      );
      case 'tasks': return (
        <>
          <div className="set-group">
            <Row title="Default sort">
              <Segmented value={s.taskSort} onChange={v => actions.setSettings({ taskSort: v })}
                options={[{ value: 'date', label: 'Date' }, { value: 'priority', label: 'Priority' }, { value: 'title', label: 'Title' }]} />
            </Row>
          </div>
          <div className="set-foot">Quick add understands “today”, “tomorrow”, weekday names, “in 3 days”, times like “9am”, “!high / !med / !low” and “#tag”.</div>
        </>
      );
      case 'habits': return (
        <>
          <div className="set-group">
            <Row title="Celebrate streak milestones" sub={MILESTONES.slice(0, 8).join(' · ') + ' days'}><Switch label="Milestones" checked={s.milestones} onChange={v => actions.setSettings({ milestones: v })} /></Row>
          </div>
          <div className="set-foot">Streaks skip days a habit isn’t scheduled, so rest days never break them.</div>
        </>
      );
      case 'manifest': return <ManifestPrivacy />;
      case 'focus': return (
        <div className="set-group">
          <Row title="Focus length" sub="minutes"><Stepper value={s.focusMinutes} min={5} max={90} step={5} onChange={v => actions.setSettings({ focusMinutes: v })} /></Row>
          <Row title="Short break" sub="minutes"><Stepper value={s.shortBreak} min={1} max={30} onChange={v => actions.setSettings({ shortBreak: v })} /></Row>
          <Row title="Long break" sub="minutes"><Stepper value={s.longBreak} min={5} max={60} step={5} onChange={v => actions.setSettings({ longBreak: v })} /></Row>
          <Row title="Long break every" sub="sessions"><Stepper value={s.longBreakEvery} min={2} max={8} onChange={v => actions.setSettings({ longBreakEvery: v })} /></Row>
          <Row title="Start breaks automatically"><Switch label="Auto-start breaks" checked={s.autoStartBreaks} onChange={v => actions.setSettings({ autoStartBreaks: v })} /></Row>
        </div>
      );
      case 'data': return (
        <>
          <div className="set-group">
            <Row title="Export backup" sub="Download everything as a JSON file">
              <button className="btn sm" onClick={() => {
                const a = document.createElement('a');
                a.href = URL.createObjectURL(new Blob([actions.exportJSON()], { type: 'application/json' }));
                a.download = `karma-backup-${new Date().toISOString().slice(0, 10)}.json`;
                a.click();
              }}>Export</button>
            </Row>
            <Row title="Import backup" sub="Replaces the data in this browser">
              <button className="btn sm" onClick={() => file.current?.click()}>Import</button>
              <input ref={file} type="file" accept="application/json" hidden onChange={async e => {
                const f = e.target.files?.[0]; if (!f) return;
                try { actions.importJSON(await f.text()); toast('Backup imported'); } catch { toast('That file isn’t a Karma backup'); }
                e.target.value = '';
              }} />
            </Row>
            <Row title="Load sample data" sub="Replaces your tasks and habits with examples"><button className="btn sm" onClick={() => { if (confirm('Replace your data with sample data?')) actions.loadSample(); }}>Load</button></Row>
            <Row title="Replay onboarding"><button className="btn sm" onClick={() => actions.setSettings({ onboarded: false })}>Replay</button></Row>
          </div>
          <div className="set-group">
            <Row title="Delete all data" sub="Removes every task, habit and focus session in this browser">
              <button className="btn sm danger" onClick={() => { if (confirm('Delete everything? This cannot be undone.')) { actions.resetAll(); toast('All data deleted'); } }}>Delete</button>
            </Row>
          </div>
        </>
      );
      case 'about': return (
        <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 14, textAlign: 'center' }}>
          <KarmaAppIcon size={96} />
          <div><div style={{ fontSize: 24, fontWeight: 700 }}>Karma</div><div className="tiny muted">Web · Version 1.0</div></div>
          <div className="card" style={{ width: '100%' }}>
            <div style={{ fontStyle: 'italic' }}>{SHLOKA}</div>
            <div className="muted" style={{ marginTop: 6, fontSize: 14 }}>{MEANING}</div>
            <div className="tiny muted" style={{ marginTop: 6 }}>Bhagavad Gita 2.47</div>
          </div>
          <div style={{ color: 'var(--saffron-deep)', fontWeight: 600, fontSize: 14 }}>{TAGLINE}</div>
        </div>
      );
    }
  };

  const current = PANES.find(p => p.id === pane)!;
  return (
    <div className={`page ${pane === 'stats' ? 'wide' : ''}`}>
      <div className="page-head"><h1>Settings</h1></div>
      <div className="settings-layout">
        <nav className="settings-nav" aria-label="Settings sections">
          {PANES.map(p => (
            <button key={p.id} className={`side-item ${pane === p.id ? 'active' : ''}`} onClick={() => setPane(p.id)}>
              <span className="ico" style={{ background: p.color }}><p.icon size={14} /></span>{p.name}
            </button>
          ))}
        </nav>
        <div className="settings-body">
          {pane !== 'stats' && <h2 style={{ margin: '4px 0 14px', fontSize: 18 }}>{current.name}</h2>}
          {body()}
        </div>
      </div>
    </div>
  );
}

export { Sun, Moon, MonitorSmartphone };

function ManifestPrivacy() {
  const s = useDB(d => d.settings);
  const vault = useVault();
  const [pin, setPin] = useState('');
  const [pin2, setPin2] = useState('');
  const [busy, setBusy] = useState(false);
  const valid = /^\d{4,12}$/.test(pin) && pin === pin2;
  if (s.manifestLock && vault.locked) {
    return <div className="set-foot">Manifest is locked. Open Manifest and enter your PIN to change these settings.</div>;
  }
  return (
    <>
      {!s.manifestLock ? (
        <>
          <div className="set-group">
            <Row title="PIN" sub="4–12 digits"><input className="field" style={{ width: 150 }} type="password" inputMode="numeric" value={pin} onChange={e => setPin(e.target.value.replace(/\D/g, ''))} aria-label="New PIN" /></Row>
            <Row title="Confirm PIN"><input className="field" style={{ width: 150 }} type="password" inputMode="numeric" value={pin2} onChange={e => setPin2(e.target.value.replace(/\D/g, ''))} aria-label="Confirm PIN" /></Row>
            <Row title="Lock Manifest">
              <button className="btn sm primary" disabled={!valid || busy} style={{ opacity: valid ? 1 : 0.4 }}
                onClick={async () => { setBusy(true); await enableLock(pin); setBusy(false); setPin(''); setPin2(''); toast('Manifest is now protected'); }}>Turn on</button>
            </Row>
          </div>
          <div className="set-foot">With the lock on, your goals, notes and affirmations are encrypted in this browser with a key made from your PIN, so they can’t be read without it, not even from the browser’s storage. If you forget the PIN they can’t be recovered.</div>
        </>
      ) : (
        <>
          <div className="set-group">
            <Row title="Lock automatically">
              <select className="field" style={{ width: 190 }} value={s.manifestAutoLock} onChange={e => actions.setSettings({ manifestAutoLock: Number(e.target.value) })}>
                <option value={0}>When I leave the tab</option>
                <option value={1}>After 1 minute idle</option>
                <option value={5}>After 5 minutes idle</option>
                <option value={15}>After 15 minutes idle</option>
              </select>
            </Row>
            <Row title="Lock now"><button className="btn sm" onClick={() => lock()}>Lock</button></Row>
            <Row title="Turn off lock" sub="Stores your goals unencrypted again"><button className="btn sm danger" onClick={() => { if (confirm('Turn off the Manifest lock?')) disableLock(); }}>Turn off</button></Row>
          </div>
          <div className="set-foot">Locked goals are encrypted with AES-GCM. Pinned goals disappear from Today while Manifest is locked.</div>
        </>
      )}
    </>
  );
}
