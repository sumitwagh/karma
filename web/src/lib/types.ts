export type Priority = 0 | 1 | 2 | 3; // none, low, medium, high
export type When = 'inbox' | 'anytime' | 'someday';

export interface ChecklistItem { id: string; title: string; done: boolean }

export interface Task {
  id: string;
  title: string;
  notes: string;
  priority: Priority;
  when: When;
  dueDate: string | null; // ISO date (yyyy-mm-dd)
  dueTime: string | null; // HH:mm
  tags: string[];
  checklist: ChecklistItem[];
  listId: string | null;
  completedAt: string | null; // ISO datetime
  createdAt: string;
  order: number;
  /** Locked on its own: notes and checklist are encrypted, the title stays visible. */
  locked?: boolean;
  /** Encrypted private content ("k1." blob, see lockbox.ts), when the task is protected. */
  sealed?: string | null;
  /** What the blob covers: 'task' (notes + checklist) or 'list' (everything; the task's list is locked). */
  sealScope?: 'task' | 'list' | null;
  /** True while the content is only available encrypted (locked). Plain fields are blank then. */
  veiled?: boolean;
  /** Encrypted fields from other apps that this one doesn't show, kept so re-encrypting never drops them. */
  sealedExtra?: Record<string, unknown>;
}

export interface TaskList { id: string; name: string; color: string; icon: string; locked?: boolean }

export type HabitFrequency = 'daily' | 'specificDays' | 'weekly';

export interface Habit {
  id: string;
  name: string;
  description: string;
  icon: string; // emoji
  color: string;
  frequency: HabitFrequency;
  weekdays: number[]; // 0=Sun..6=Sat, for specificDays
  timesPerWeek: number; // for weekly
  goalType: 'all' | 'amount';
  target: number; // per-day target count
  unit: string;
  startDate: string; // yyyy-mm-dd
  endDate: string | null;
  goalDays: number; // 0 = forever
  archived: boolean;
  createdAt: string;
  achievedAt: string | null;
  order: number;
  logs: Record<string, number>; // yyyy-mm-dd -> count
  notes: Record<string, string>;
}

export interface FocusSession {
  id: string;
  startedAt: string;
  minutes: number;
  kind: 'focus' | 'break';
  completed: boolean;
  taskId: string | null;
}

export interface Settings {
  theme: 'system' | 'light' | 'dark';
  sound: boolean;
  celebrations: boolean;
  milestones: boolean;
  focusMinutes: number;
  shortBreak: number;
  longBreak: number;
  longBreakEvery: number;
  autoStartBreaks: boolean;
  taskSort: 'date' | 'priority' | 'title';
  weekStartsOn: 0 | 1;
  name: string;
  onboarded: boolean;
  badge: boolean;
  manifestLock: boolean;
  manifestAutoLock: number; // minutes; 0 = when the tab is hidden
  /** Encrypted check value that proves the lock password (empty until a password is set). Synced. */
  lockCheck: string;
  /** Optional hint shown when unlocking. Synced, stored in plain text. */
  lockHint: string;
  /** Re-lock locked lists and tasks after this many idle minutes; 0 = when the tab is hidden. */
  lockAfter: number;
}

export type ManifestCategory = 'fitness' | 'health' | 'learning' | 'career' | 'finance' | 'growth' | 'lifestyle' | 'relationships' | 'creativity' | 'other';
export type ManifestTracking = 'amount' | 'milestones' | 'days';
export type ManifestStatus = 'notStarted' | 'inProgress' | 'completed' | 'paused';
export type ManifestNoteKind = 'affirmation' | 'reason' | 'reflection';

export interface ManifestMilestone { id: string; title: string; done: boolean; doneAt: string | null }
export interface ManifestLog { id: string; date: string; amount: number; note: string } // date = ISO datetime
export interface ManifestNote { id: string; text: string; kind: ManifestNoteKind; createdAt: string }

export interface Manifestation {
  id: string;
  title: string;
  details: string;
  category: ManifestCategory;
  tracking: ManifestTracking;
  status: ManifestStatus;
  target: number;
  baseline: number;
  unit: string;
  startDate: string; // yyyy-mm-dd
  deadline: string | null;
  affirmation: string;
  milestones: ManifestMilestone[];
  logs: ManifestLog[];
  notes: ManifestNote[];
  createdAt: string;
  completedAt: string | null;
  celebrated: number;
  order: number;
  pinned?: boolean; // shown as a widget on Today
}

export interface Countdown { id: string; title: string; date: string; color: string }

/** A picture on the vision board, optionally tied to one goal. The image itself lives in media.ts. */
export interface VisionImage {
  id: string;
  manifestationId: string | null;
  caption: string;
  width: number;
  height: number;
  /** Path in cloud storage once uploaded ("<user>/<id>.jpg"), null while only on this device. */
  path: string | null;
  createdAt: string;
  order: number;
}

export type BookStatus = 'reading' | 'want' | 'done';

export interface Book {
  id: string;
  title: string;
  author: string;
  status: BookStatus;
  /** A cover from the web (Open Library), used when there's no uploaded cover. */
  coverUrl: string | null;
  /** An uploaded cover picture (media id) and its cloud path once uploaded. */
  coverId: string | null;
  coverPath: string | null;
  totalPages: number;   // 0 = unknown; progress is tracked as a percentage then
  currentPage: number;
  percent: number;      // used when totalPages is 0
  startedAt: string | null;   // yyyy-mm-dd
  finishedAt: string | null;  // yyyy-mm-dd
  rating: number;       // 0–5
  notes: string;
  createdAt: string;
  order: number;
}

export interface DB {
  version: 1;
  tasks: Task[];
  lists: TaskList[];
  habits: Habit[];
  focus: FocusSession[];
  countdowns: Countdown[];
  manifestations: Manifestation[];
  images: VisionImage[];
  books: Book[];
  settings: Settings;
}
