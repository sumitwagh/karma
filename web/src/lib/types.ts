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
}

export interface TaskList { id: string; name: string; color: string; icon: string }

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

export interface DB {
  version: 1;
  tasks: Task[];
  lists: TaskList[];
  habits: Habit[];
  focus: FocusSession[];
  countdowns: Countdown[];
  manifestations: Manifestation[];
  settings: Settings;
}
