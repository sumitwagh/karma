import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { BookOpen, BookMarked, CheckCircle2, ImagePlus, Loader2, Minus, Plus, Search, Star, Trash2, X } from 'lucide-react';
import type { Book, BookStatus } from '../lib/types';
import { actions, newBook, useDB } from '../lib/store';
import { dkey, today, todayKey } from '../lib/dates';
import { play } from '../lib/sound';
import { celebrate, toast } from '../lib/feedback';
import { Empty, Modal } from '../components/ui';
import { prepareImage, putLocal, removeLocal, trashCloud, useMedia } from '../lib/media';
import { uid } from '../lib/dates';

/**
 * Books: what you're reading, want to read, and have finished.
 * Covers come from an upload or from Open Library (when you add a book by searching).
 */

const SHELVES: { id: BookStatus; name: string; icon: typeof BookOpen; color: string; empty: string }[] = [
  { id: 'reading', name: 'Currently Reading', icon: BookOpen, color: '#C9912A', empty: 'Nothing open right now. Pick something from Want to Read, or add a book.' },
  { id: 'want', name: 'Want to Read', icon: BookMarked, color: '#2F7FA6', empty: 'Your reading list is empty. Add books you’d like to read next.' },
  { id: 'done', name: 'Completed', icon: CheckCircle2, color: '#2F8F5B', empty: 'Finished books rest here, with your rating and notes.' },
];

export const progressOf = (b: Book) => (b.status === 'done' ? 1 : b.totalPages > 0 ? Math.min(1, b.currentPage / b.totalPages) : Math.min(1, b.percent / 100));
const pct = (b: Book) => Math.round(progressOf(b) * 100);

export function BooksView() {
  const books = useDB(d => d.books);
  const [shelf, setShelf] = useState<BookStatus>(() => (localStorage.getItem('karma.books.shelf') as BookStatus) || 'reading');
  const [open, setOpen] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);
  const [query, setQuery] = useState('');
  const choose = (s: BookStatus) => { setShelf(s); localStorage.setItem('karma.books.shelf', s); play('tap'); };

  const byShelf = useMemo(() => {
    const m: Record<BookStatus, Book[]> = { reading: [], want: [], done: [] };
    const q = query.trim().toLowerCase();
    for (const b of books) if (!q || b.title.toLowerCase().includes(q) || b.author.toLowerCase().includes(q)) m[b.status].push(b);
    m.reading.sort((a, b) => b.order - a.order);
    m.want.sort((a, b) => a.order - b.order);
    m.done.sort((a, b) => (b.finishedAt ?? '').localeCompare(a.finishedAt ?? '') || b.order - a.order);
    return m;
  }, [books, query]);

  const year = new Date().getFullYear();
  const doneThisYear = books.filter(b => b.status === 'done' && b.finishedAt?.startsWith(String(year))).length;
  const pagesRead = books.reduce((n, b) => n + (b.status === 'done' ? b.totalPages : b.status === 'reading' ? b.currentPage : 0), 0);
  const current = SHELVES.find(s => s.id === shelf)!;
  const list = byShelf[shelf];
  const openBook = books.find(b => b.id === open) ?? null;

  return (
    <div className="pane">
      <div className="page books-page">
        <div className="page-head">
          <BookOpen size={24} color="#C9912A" style={{ flex: 'none' }} />
          <h1>Books</h1>
          <div className="grow" />
          <button className="btn primary sm" onClick={() => { setAdding(true); play('tap'); }}><Plus size={14} /> Add book</button>
        </div>

        <div className="bk-stats">
          <div><b>{byShelf.reading.length}</b><span>reading now</span></div>
          <div><b>{doneThisYear}</b><span>finished in {year}</span></div>
          <div><b>{pagesRead.toLocaleString()}</b><span>pages read</span></div>
        </div>

        <div className="bk-tabs" role="tablist" aria-label="Shelves">
          {SHELVES.map(s => (
            <button key={s.id} role="tab" aria-selected={shelf === s.id} className={shelf === s.id ? 'on' : ''} onClick={() => choose(s.id)}>
              <s.icon size={15} color={shelf === s.id ? undefined : s.color} />{s.name}<span className="n">{books.filter(b => b.status === s.id).length}</span>
            </button>
          ))}
        </div>

        {books.length > 6 && (
          <div className="bk-search">
            <Search size={15} />
            <input value={query} placeholder="Search your books" aria-label="Search your books" onChange={e => setQuery(e.target.value)} />
            {query && <button className="icon-btn" aria-label="Clear search" onClick={() => setQuery('')}><X size={14} /></button>}
          </div>
        )}

        {list.length === 0 ? (
          <Empty icon={<current.icon size={30} />} color={current.color} title={query ? 'No matches' : current.name} text={query ? 'No book on this shelf matches your search.' : current.empty}>
            {!query && <button className="btn sm" onClick={() => setAdding(true)}><Plus size={14} /> Add a book</button>}
          </Empty>
        ) : shelf === 'reading' ? (
          <div className="bk-reading">{list.map(b => <ReadingCard key={b.id} book={b} onOpen={() => setOpen(b.id)} />)}</div>
        ) : (
          <div className="bk-grid">
            {list.map(b => (
              <button key={b.id} className="bk-tile" onClick={() => { setOpen(b.id); play('tap'); }}>
                <Cover book={b} />
                <span className="t">{b.title || 'Untitled'}</span>
                <span className="a">{b.author}</span>
                {b.status === 'done' && b.rating > 0 && <Stars value={b.rating} small />}
                {b.status === 'want' && b.totalPages > 0 && <span className="a">{b.totalPages} pages</span>}
              </button>
            ))}
          </div>
        )}
      </div>

      {adding && <AddBook shelf={shelf} onClose={() => setAdding(false)} onAdded={b => { setAdding(false); choose(b.status); }} />}
      {openBook && <BookEditor key={openBook.id} book={openBook} onClose={() => setOpen(null)} />}
    </div>
  );
}

// ——— Pieces ———

/** A book cover: uploaded picture, then web cover, then a generated one. */
export function Cover({ book, size = 'm' }: { book: Pick<Book, 'title' | 'author' | 'coverId' | 'coverPath' | 'coverUrl'>; size?: 's' | 'm' | 'l' }) {
  const media = useMedia(book.coverId, book.coverPath);
  const [broken, setBroken] = useState(false);
  const src = media.url ?? (!book.coverId && book.coverUrl && !broken ? book.coverUrl : null);
  if (src) return <span className={`bk-cover ${size}`}><img src={src} alt="" loading="lazy" referrerPolicy="no-referrer" onError={() => setBroken(true)} /></span>;
  if (book.coverId && media.status === 'loading') return <span className={`bk-cover ${size} ph`}><Loader2 size={16} className="spin" /></span>;
  // Generated cover: a warm colour from the title, with the title set in the serif.
  let h = 0;
  for (const c of book.title) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  const hues = ['#4A6B12', '#B5652B', '#2F7FA6', '#7E5BA6', '#C2412D', '#2F8F5B', '#8C7B62', '#C9912A'];
  return (
    <span className={`bk-cover ${size} gen`} style={{ background: hues[h % hues.length] }} aria-hidden>
      <b>{book.title || 'Untitled'}</b>
      {book.author && <i>{book.author}</i>}
    </span>
  );
}

function Stars({ value, onChange, small }: { value: number; onChange?: (v: number) => void; small?: boolean }) {
  return (
    <span className={`bk-stars ${small ? 'small' : ''}`} role={onChange ? 'radiogroup' : 'img'} aria-label={`${value} of 5 stars`}>
      {[1, 2, 3, 4, 5].map(n => onChange
        ? <button key={n} type="button" role="radio" aria-checked={value === n} aria-label={`${n} star${n > 1 ? 's' : ''}`} onClick={() => { onChange(value === n ? 0 : n); play('tap'); }}>
            <Star size={22} fill={n <= value ? 'currentColor' : 'none'} />
          </button>
        : <Star key={n} size={small ? 11 : 14} fill={n <= value ? 'currentColor' : 'none'} />)}
    </span>
  );
}

function Bar({ value }: { value: number }) {
  return <div className="bk-bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(value * 100)}><i style={{ width: `${value * 100}%` }} /></div>;
}

/** Finish a book, with a little celebration. */
function finish(b: Book) {
  actions.patchBook(b.id, { status: 'done', finishedAt: todayKey(), startedAt: b.startedAt ?? todayKey(), currentPage: b.totalPages || b.currentPage, percent: 100, order: Date.now() });
  play('success');
  celebrate({ title: 'Book finished', message: `“${b.title}” — well read.`, emoji: '📚', big: false });
}

function ReadingCard({ book: b, onOpen }: { book: Book; onOpen: () => void }) {
  const [page, setPage] = useState<string>('');
  const p = progressOf(b);
  const step = (delta: number) => {
    if (b.totalPages > 0) {
      const next = Math.max(0, Math.min(b.totalPages, b.currentPage + delta));
      actions.patchBook(b.id, { currentPage: next });
      if (next >= b.totalPages) finish(b); else play('tap');
    } else {
      const next = Math.max(0, Math.min(100, b.percent + (delta > 0 ? 5 : -5)));
      actions.patchBook(b.id, { percent: next });
      if (next >= 100) finish(b); else play('tap');
    }
  };
  const setTo = () => {
    const n = Number(page);
    if (!Number.isFinite(n) || n < 0) return;
    if (b.totalPages > 0) {
      const next = Math.min(b.totalPages, Math.round(n));
      actions.patchBook(b.id, { currentPage: next });
      if (next >= b.totalPages) finish(b); else play('drop');
    } else {
      const next = Math.min(100, Math.round(n));
      actions.patchBook(b.id, { percent: next });
      if (next >= 100) finish(b); else play('drop');
    }
    setPage('');
  };
  return (
    <div className="bk-card">
      <button className="bk-card-cover" onClick={onOpen} aria-label={`Open ${b.title}`}><Cover book={b} size="l" /></button>
      <div className="bk-card-body">
        <button className="bk-card-title" onClick={onOpen}>
          <b>{b.title || 'Untitled'}</b>
          {b.author && <span className="muted">{b.author}</span>}
        </button>
        <div className="bk-progress">
          <Bar value={p} />
          <div className="row tiny muted">
            <span className="grow">{b.totalPages > 0 ? `Page ${b.currentPage} of ${b.totalPages}` : 'Progress'}</span>
            <b className="bk-pct">{pct(b)}%</b>
          </div>
        </div>
        <div className="bk-actions">
          <div className="stepper" aria-label="Change progress">
            <button aria-label={b.totalPages ? 'Back 10 pages' : 'Back 5 percent'} onClick={() => step(-10)}><Minus size={14} /></button>
            <span>{b.totalPages ? '10 pages' : '5%'}</span>
            <button aria-label={b.totalPages ? 'Forward 10 pages' : 'Forward 5 percent'} onClick={() => step(10)}><Plus size={14} /></button>
          </div>
          <input className="field bk-page" inputMode="numeric" placeholder={b.totalPages ? 'Page…' : '%…'} aria-label={b.totalPages ? 'Current page' : 'Percent read'}
            value={page} onChange={e => setPage(e.target.value.replace(/\D/g, ''))} onKeyDown={e => { if (e.key === 'Enter') setTo(); }} onBlur={() => { if (page) setTo(); }} />
          <button className="btn sm" onClick={() => finish(b)}><CheckCircle2 size={14} /> Finished</button>
        </div>
        {b.startedAt && <div className="tiny muted">Started {new Date(b.startedAt + 'T12:00').toLocaleDateString(undefined, { day: 'numeric', month: 'short' })}</div>}
      </div>
    </div>
  );
}

// ——— Adding a book ———

interface Found { key: string; title: string; author: string; pages: number; coverUrl: string | null; year: number | null }

async function searchOpenLibrary(q: string, signal: AbortSignal): Promise<Found[]> {
  const url = `https://openlibrary.org/search.json?q=${encodeURIComponent(q)}&fields=key,title,author_name,number_of_pages_median,cover_i,first_publish_year&limit=8`;
  const res = await fetch(url, { signal });
  if (!res.ok) throw new Error('Search failed');
  const json = await res.json() as { docs?: { key: string; title?: string; author_name?: string[]; number_of_pages_median?: number; cover_i?: number; first_publish_year?: number }[] };
  return (json.docs ?? []).filter(d => d.title).map(d => ({
    key: d.key, title: d.title!, author: (d.author_name ?? []).slice(0, 2).join(', '),
    pages: Math.max(0, Math.round(d.number_of_pages_median ?? 0)),
    coverUrl: d.cover_i ? `https://covers.openlibrary.org/b/id/${d.cover_i}-L.jpg` : null,
    year: d.first_publish_year ?? null,
  }));
}

function AddBook({ shelf, onClose, onAdded }: { shelf: BookStatus; onClose: () => void; onAdded: (b: Book) => void }) {
  const [q, setQ] = useState('');
  const [results, setResults] = useState<Found[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const [status, setStatus] = useState<BookStatus>(shelf);
  const online = typeof navigator === 'undefined' || navigator.onLine;

  useEffect(() => {
    const term = q.trim();
    if (term.length < 3 || !online) { setResults(null); setBusy(false); return; }
    const ctl = new AbortController();
    setBusy(true); setFailed(false);
    const t = setTimeout(() => {
      searchOpenLibrary(term, ctl.signal)
        .then(r => { setResults(r); setBusy(false); })
        .catch(e => { if ((e as Error).name !== 'AbortError') { setFailed(true); setBusy(false); } });
    }, 350);
    return () => { clearTimeout(t); ctl.abort(); };
  }, [q, online]);

  const add = (p: Partial<Book>) => {
    const b = newBook({
      status, order: Date.now(), ...p,
      startedAt: status === 'reading' || status === 'done' ? todayKey() : null,
      finishedAt: status === 'done' ? todayKey() : null,
      percent: status === 'done' ? 100 : 0,
    });
    if (status === 'done') b.currentPage = b.totalPages;
    actions.saveBook(b);
    play('success');
    toast(`Added “${b.title}”`, () => actions.deleteBook(b.id));
    onAdded(b);
  };

  return (
    <Modal title="Add a book" onClose={onClose}>
      <div className="bk-add">
        <div className="segmented" role="tablist" aria-label="Shelf">
          {SHELVES.map(s => <button key={s.id} role="tab" aria-selected={status === s.id} className={status === s.id ? 'on' : ''} onClick={() => setStatus(s.id)}>{s.id === 'reading' ? 'Reading' : s.id === 'want' ? 'Want to Read' : 'Completed'}</button>)}
        </div>
        <div className="bk-search big">
          <Search size={16} />
          <input autoFocus value={q} placeholder="Title, author or ISBN" aria-label="Search for a book" onChange={e => setQ(e.target.value)} />
          {busy && <Loader2 size={16} className="spin" />}
        </div>
        {!online && <p className="tiny muted">You’re offline, so search isn’t available. Add the book by hand below.</p>}
        {failed && <p className="tiny muted">Search isn’t responding right now. Add the book by hand below.</p>}
        {results && results.length === 0 && !busy && <p className="tiny muted">No matches. Try fewer words, or add it by hand.</p>}
        {results && results.length > 0 && (
          <ul className="bk-results">
            {results.map(r => (
              <li key={r.key}>
                <button onClick={() => add({ title: r.title, author: r.author, totalPages: r.pages, coverUrl: r.coverUrl })}>
                  <Cover book={{ title: r.title, author: r.author, coverId: null, coverPath: null, coverUrl: r.coverUrl }} size="s" />
                  <span className="grow"><b>{r.title}</b><span className="tiny muted">{[r.author, r.year, r.pages ? `${r.pages} pages` : ''].filter(Boolean).join(' · ')}</span></span>
                  <Plus size={16} />
                </button>
              </li>
            ))}
          </ul>
        )}
        <button className="btn" onClick={() => add({ title: q.trim() || 'New book' })}><Plus size={14} /> {q.trim() ? `Add “${q.trim()}” by hand` : 'Add by hand'}</button>
        <p className="tiny muted">Search results and covers come from Open Library. Only what you type in the search box is sent to them.</p>
      </div>
    </Modal>
  );
}

// ——— Book details ———

function Field({ label, children }: { label: string; children: ReactNode }) {
  return <label className="bk-field"><span>{label}</span>{children}</label>;
}

function BookEditor({ book, onClose }: { book: Book; onClose: () => void }) {
  const [b, setB] = useState(book);
  const [uploading, setUploading] = useState(false);
  const file = useRef<HTMLInputElement>(null);
  const set = (p: Partial<Book>) => { setB(x => ({ ...x, ...p })); actions.patchBook(book.id, p); };

  const setStatus = (s: BookStatus) => {
    const p: Partial<Book> = { status: s, order: Date.now() };
    if (s === 'reading' && !b.startedAt) p.startedAt = todayKey();
    if (s === 'done') { p.finishedAt = b.finishedAt ?? todayKey(); p.startedAt = b.startedAt ?? todayKey(); p.currentPage = b.totalPages || b.currentPage; p.percent = 100; }
    if (s !== 'done') p.finishedAt = null;
    if (s === 'want') { p.startedAt = null; p.currentPage = 0; p.percent = 0; }
    set(p);
    if (s === 'done' && book.status !== 'done') { play('success'); celebrate({ title: 'Book finished', message: `“${b.title}” — well read.`, emoji: '📚', big: false }); }
    else play('tap');
  };

  const upload = async (f: File) => {
    setUploading(true);
    try {
      const { blob } = await prepareImage(f, 900);
      const id = uid();
      await putLocal(id, blob, false);
      if (b.coverId) { trashCloud(b.coverPath); void removeLocal(b.coverId); }
      set({ coverId: id, coverPath: null });
      play('drop');
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Couldn’t use that picture');
    } finally {
      setUploading(false);
    }
  };
  const removeCover = () => {
    if (b.coverId) { trashCloud(b.coverPath); void removeLocal(b.coverId); }
    set({ coverId: null, coverPath: null, coverUrl: b.coverId ? b.coverUrl : null });
  };

  return (
    <Modal title={b.title || 'Book'} onClose={onClose}>
      <div className="bk-editor">
        <div className="bk-editor-top">
          <div className="bk-editor-cover">
            <Cover book={b} size="l" />
            <div className="row" style={{ justifyContent: 'center', gap: 4 }}>
              <button className="btn ghost sm" disabled={uploading} onClick={() => file.current?.click()}>{uploading ? <Loader2 size={14} className="spin" /> : <ImagePlus size={14} />} {b.coverId || b.coverUrl ? 'Change' : 'Add cover'}</button>
              {(b.coverId || b.coverUrl) && <button className="icon-btn" aria-label="Remove cover" onClick={removeCover}><X size={14} /></button>}
            </div>
            <input ref={file} type="file" accept="image/*" hidden onChange={e => { const f = e.target.files?.[0]; if (f) void upload(f); e.target.value = ''; }} />
          </div>
          <div className="grow stack">
            <Field label="Title"><input className="field" value={b.title} onChange={e => set({ title: e.target.value })} /></Field>
            <Field label="Author"><input className="field" value={b.author} onChange={e => set({ author: e.target.value })} /></Field>
          </div>
        </div>

        <div className="segmented" role="tablist" aria-label="Shelf">
          {SHELVES.map(s => <button key={s.id} role="tab" aria-selected={b.status === s.id} className={b.status === s.id ? 'on' : ''} onClick={() => setStatus(s.id)}>{s.id === 'reading' ? 'Reading' : s.id === 'want' ? 'Want to Read' : 'Completed'}</button>)}
        </div>

        <div className="bk-two">
          <Field label="Pages in the book"><input className="field" inputMode="numeric" value={b.totalPages || ''} placeholder="Unknown"
            onChange={e => { const n = Number(e.target.value.replace(/\D/g, '')) || 0; set({ totalPages: n, currentPage: Math.min(b.currentPage, n || b.currentPage) }); }} /></Field>
          {b.status === 'reading' && (b.totalPages > 0
            ? <Field label="Current page"><input className="field" inputMode="numeric" value={b.currentPage || ''} placeholder="0"
                onChange={e => set({ currentPage: Math.min(b.totalPages, Number(e.target.value.replace(/\D/g, '')) || 0) })} /></Field>
            : <Field label={`Progress · ${b.percent}%`}><input type="range" min={0} max={100} step={1} value={b.percent} onChange={e => set({ percent: Number(e.target.value) })} /></Field>)}
        </div>
        {b.status !== 'want' && (
          <div className="bk-two">
            <Field label="Started"><input className="field" type="date" value={b.startedAt ?? ''} max={dkey(today())} onChange={e => set({ startedAt: e.target.value || null })} /></Field>
            {b.status === 'done' && <Field label="Finished"><input className="field" type="date" value={b.finishedAt ?? ''} min={b.startedAt ?? undefined} max={dkey(today())} onChange={e => set({ finishedAt: e.target.value || null })} /></Field>}
          </div>
        )}
        {b.status === 'reading' && <Bar value={progressOf(b)} />}
        {b.status === 'done' && <Field label="Your rating"><Stars value={b.rating} onChange={v => set({ rating: v })} /></Field>}
        <Field label="Notes"><textarea className="field bk-notes" value={b.notes} placeholder="Thoughts, quotes, what stayed with you…" onChange={e => set({ notes: e.target.value })} /></Field>

        <div className="row" style={{ marginTop: 6 }}>
          <span className="tiny muted grow">Added {new Date(b.createdAt).toLocaleDateString()}</span>
          <button className="btn danger sm" onClick={() => {
            if (!confirm(`Delete “${b.title}”?`)) return;
            actions.deleteBook(b.id);
            if (b.coverId) { trashCloud(b.coverPath); void removeLocal(b.coverId); }
            toast('Book deleted');
            onClose();
          }}><Trash2 size={14} /> Delete</button>
        </div>
      </div>
    </Modal>
  );
}
