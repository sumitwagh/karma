import { useCallback, useEffect, useRef, useState, type DragEvent } from 'react';
import { ChevronLeft, ChevronRight, ImagePlus, Loader2, Sparkles, Trash2, X } from 'lucide-react';
import type { VisionImage } from '../lib/types';
import { actions, useDB } from '../lib/store';
import { uid } from '../lib/dates';
import { play } from '../lib/sound';
import { toast } from '../lib/feedback';
import { prepareImage, putLocal, removeLocal, trashCloud, useMedia } from '../lib/media';
import { cat } from '../lib/manifest';

/**
 * The vision board: pictures of what you're manifesting. Each picture can belong to a goal
 * (it then also appears on that goal) or stand on its own.
 */

const MAX_FILES = 20;

/** Add picked or dropped pictures to the board (optionally for one goal). */
export async function addPictures(files: FileList | File[], manifestationId: string | null): Promise<number> {
  const list = [...files].filter(f => f.type.startsWith('image/') || /\.(heic|heif|jpe?g|png|webp|gif|avif)$/i.test(f.name)).slice(0, MAX_FILES);
  let added = 0;
  for (const f of list) {
    try {
      const { blob, width, height } = await prepareImage(f);
      const id = uid();
      await putLocal(id, blob, true);
      actions.addImage({ id, manifestationId, caption: '', width, height, path: null, createdAt: new Date().toISOString(), order: Date.now() + added });
      added++;
    } catch (e) {
      toast(e instanceof Error ? e.message : `Couldn’t add ${f.name}`);
    }
  }
  if (added) { play('drop'); toast(added === 1 ? 'Picture added to your vision board' : `${added} pictures added to your vision board`); }
  return added;
}

export function deletePicture(img: VisionImage) {
  actions.deleteImage(img.id);
  void removeLocal(img.id);
  trashCloud(img.path);
  play('uncheck');
}

function useDropZone(onFiles: (f: FileList) => void) {
  const [over, setOver] = useState(false);
  const handlers = {
    onDragOver: (e: DragEvent) => { if ([...e.dataTransfer.types].includes('Files')) { e.preventDefault(); setOver(true); } },
    onDragLeave: (e: DragEvent) => { if (e.currentTarget === e.target) setOver(false); },
    onDrop: (e: DragEvent) => { e.preventDefault(); setOver(false); if (e.dataTransfer.files.length) onFiles(e.dataTransfer.files); },
  };
  return { over, handlers };
}

export function AddPicturesButton({ goalId, label = 'Add pictures', className = 'btn sm' }: { goalId: string | null; label?: string; className?: string }) {
  const ref = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const pick = async (files: FileList | null) => {
    if (!files?.length) return;
    setBusy(true);
    await addPictures(files, goalId);
    setBusy(false);
  };
  return (
    <>
      <button className={className} disabled={busy} onClick={() => ref.current?.click()}>
        {busy ? <Loader2 size={14} className="spin" /> : <ImagePlus size={14} />} {busy ? 'Adding…' : label}
      </button>
      <input ref={ref} type="file" accept="image/*" multiple hidden onChange={e => { void pick(e.target.files); e.target.value = ''; }} />
    </>
  );
}

/** One picture, at its natural aspect ratio. */
export function Picture({ img, onOpen, compact }: { img: VisionImage; onOpen?: () => void; compact?: boolean }) {
  const media = useMedia(img.id, img.path, true);
  return (
    <button className={`vb-pic ${compact ? 'compact' : ''}`} style={{ aspectRatio: compact ? undefined : `${img.width} / ${img.height}` }} onClick={onOpen} aria-label={img.caption || 'Open picture'}>
      {media.url ? <img src={media.url} alt={img.caption} loading="lazy" draggable={false} />
        : <span className="vb-ph">{media.status === 'loading' ? <Loader2 size={18} className="spin" /> : media.status === 'missing' && !img.path ? 'Waiting for upload' : <ImagePlus size={18} />}</span>}
      {img.caption && !compact && <span className="vb-cap">{img.caption}</span>}
    </button>
  );
}

export function VisionBoard() {
  const images = useDB(d => d.images);
  const goals = useDB(d => d.manifestations);
  const [filter, setFilter] = useState<string>('all');
  const [open, setOpen] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const lockOn = useDB(d => d.settings.manifestLock);
  const drop = useDropZone(files => { setBusy(true); void addPictures(files, filter === 'all' || filter === 'free' ? null : filter).finally(() => setBusy(false)); });

  const shown = [...images]
    .filter(i => filter === 'all' || (filter === 'free' ? !i.manifestationId : i.manifestationId === filter))
    .sort((a, b) => b.order - a.order);
  const withPics = goals.filter(g => images.some(i => i.manifestationId === g.id));

  return (
    <div className={`vb ${drop.over ? 'over' : ''}`} {...drop.handlers}>
      <div className="vb-head">
        <div className="chips vb-filters">
          <button className={filter === 'all' ? 'on' : ''} onClick={() => setFilter('all')}>All <span className="n">{images.length}</span></button>
          {withPics.map(g => <button key={g.id} className={filter === g.id ? 'on' : ''} onClick={() => setFilter(g.id)}>{cat(g.category).emoji} {g.title}</button>)}
          {images.some(i => !i.manifestationId) && withPics.length > 0 && <button className={filter === 'free' ? 'on' : ''} onClick={() => setFilter('free')}>Dreams</button>}
        </div>
        <div className="grow" />
        {busy && <Loader2 size={16} className="spin muted" />}
        <AddPicturesButton goalId={filter === 'all' || filter === 'free' ? null : filter} className="btn primary sm" />
      </div>

      {images.length === 0 ? (
        <div className="vb-empty">
          <div className="vb-empty-art" aria-hidden><span /><span /><span /></div>
          <h3>See it before you live it</h3>
          <p className="muted">Add pictures of the places, people, habits and moments you’re working toward. Drop them here, or pick from your device.</p>
          <AddPicturesButton goalId={null} label="Add your first pictures" className="btn primary" />
          <p className="tiny muted">Pictures stay private to your account{lockOn ? ' and are encrypted on this device with your Manifest PIN' : ''}.</p>
        </div>
      ) : shown.length === 0 ? (
        <div className="muted" style={{ textAlign: 'center', padding: 40 }}>No pictures here yet.</div>
      ) : (
        <div className="vb-grid">
          {shown.map(img => (
            <div key={img.id} className="vb-item">
              <Picture img={img} onOpen={() => { setOpen(img.id); play('tap'); }} />
              {img.manifestationId && filter === 'all' && (() => {
                const g = goals.find(x => x.id === img.manifestationId);
                return g ? <span className="vb-goal" style={{ color: cat(g.category).color }}>{cat(g.category).emoji} {g.title}</span> : null;
              })()}
            </div>
          ))}
        </div>
      )}
      {drop.over && <div className="vb-drop"><ImagePlus size={28} /> Drop to add to your vision board</div>}
      {open && <Lightbox ids={shown.map(i => i.id)} id={open} onChange={setOpen} onClose={() => setOpen(null)} />}
    </div>
  );
}

/** A goal's own pictures, in its detail pane. */
export function GoalPictures({ goalId, color }: { goalId: string; color: string }) {
  const images = useDB(d => d.images).filter(i => i.manifestationId === goalId).sort((a, b) => b.order - a.order);
  const [open, setOpen] = useState<string | null>(null);
  const drop = useDropZone(files => void addPictures(files, goalId));
  return (
    <div className={`card vb-goal-card ${drop.over ? 'over' : ''}`} {...drop.handlers}>
      <h3><Sparkles size={15} color={color} /> Vision <span className="muted tiny" style={{ marginLeft: 'auto' }}>{images.length || ''}</span></h3>
      {images.length === 0
        ? <div className="tiny muted" style={{ marginBottom: 10 }}>Add pictures that show what this looks like when it’s real.</div>
        : <div className="vb-strip">{images.map(img => <Picture key={img.id} img={img} compact onOpen={() => setOpen(img.id)} />)}</div>}
      <AddPicturesButton goalId={goalId} label={images.length ? 'Add more' : 'Add pictures'} />
      {open && <Lightbox ids={images.map(i => i.id)} id={open} onChange={setOpen} onClose={() => setOpen(null)} />}
    </div>
  );
}

/** The first picture of a goal, as a banner on its card. */
export function GoalBanner({ goalId }: { goalId: string }) {
  const img = useDB(d => {
    let best: VisionImage | null = null;
    for (const i of d.images) if (i.manifestationId === goalId && (!best || i.order > best.order)) best = i;
    return best;
  });
  const media = useMedia(img?.id ?? null, img?.path ?? null, true);
  if (!img || !media.url) return null;
  return <div className="m-banner" aria-hidden><img src={media.url} alt="" /></div>;
}

function Lightbox({ ids, id, onChange, onClose }: { ids: string[]; id: string; onChange: (id: string) => void; onClose: () => void }) {
  const img = useDB(d => d.images.find(i => i.id === id));
  const goals = useDB(d => d.manifestations);
  const media = useMedia(img?.id ?? null, img?.path ?? null, true);
  const [caption, setCaption] = useState(img?.caption ?? '');
  useEffect(() => { setCaption(img?.caption ?? ''); }, [img?.id]); // eslint-disable-line react-hooks/exhaustive-deps
  const i = ids.indexOf(id);
  const go = useCallback((d: number) => { const n = ids[(i + d + ids.length) % ids.length]; if (n) onChange(n); }, [i, ids, onChange]);
  useEffect(() => {
    const k = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).closest('input, select, textarea')) { if (e.key === 'Escape') onClose(); return; }
      if (e.key === 'Escape') onClose();
      if (e.key === 'ArrowRight') go(1);
      if (e.key === 'ArrowLeft') go(-1);
    };
    addEventListener('keydown', k);
    return () => removeEventListener('keydown', k);
  }, [go, onClose]);
  if (!img) return null;
  const save = () => { if (caption !== img.caption) actions.patchImage(img.id, { caption: caption.slice(0, 200) }); };
  return (
    <div className="vb-light" role="dialog" aria-label="Picture" onMouseDown={e => { if (e.target === e.currentTarget) onClose(); }}>
      <button className="vb-close icon-btn" aria-label="Close" onClick={onClose}><X size={20} /></button>
      {ids.length > 1 && <button className="vb-nav prev" aria-label="Previous" onClick={() => go(-1)}><ChevronLeft size={26} /></button>}
      <figure>
        {media.url ? <img src={media.url} alt={img.caption} /> : <span className="vb-ph big"><Loader2 size={24} className="spin" /></span>}
        <figcaption>
          <input className="vb-caption" value={caption} placeholder="Add a caption…" maxLength={200} aria-label="Caption"
            onChange={e => setCaption(e.target.value)} onBlur={save} onKeyDown={e => { if (e.key === 'Enter') { save(); (e.target as HTMLInputElement).blur(); } }} />
          <div className="row">
            <select className="field vb-goal-select" value={img.manifestationId ?? ''} aria-label="Goal" onChange={e => actions.patchImage(img.id, { manifestationId: e.target.value || null })}>
              <option value="">Not tied to a goal</option>
              {goals.map(g => <option key={g.id} value={g.id}>{cat(g.category).emoji} {g.title}</option>)}
            </select>
            <span className="tiny" style={{ opacity: 0.7 }}>{i + 1} / {ids.length}</span>
            <div className="grow" />
            <button className="btn sm danger" onClick={() => {
              if (!confirm('Remove this picture from your vision board?')) return;
              const next = ids.length > 1 ? ids[(i + 1) % ids.length] : null;
              deletePicture(img);
              if (next && next !== img.id) onChange(next); else onClose();
            }}><Trash2 size={14} /> Remove</button>
          </div>
        </figcaption>
      </figure>
      {ids.length > 1 && <button className="vb-nav next" aria-label="Next" onClick={() => go(1)}><ChevronRight size={26} /></button>}
    </div>
  );
}
