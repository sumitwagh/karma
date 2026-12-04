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
}

export interface Countdown { id: string; title: string; date: string; color: string }

export interface DB {
  version: 1;
  tasks: Task[];
  lists: TaskList[];
  habits: Habit[];
  focus: FocusSession[];
  countdowns: Countdown[];
  settings: Settings;
}
