// Minimal browser globals so the app's modules load under Node (run with: npx tsx tests/<file>.mts).
const mem = new Map<string, string>();
const g = globalThis as Record<string, unknown>;
g.localStorage = { getItem: (k: string) => mem.get(k) ?? null, setItem: (k: string, v: string) => { mem.set(k, String(v)); }, removeItem: (k: string) => { mem.delete(k); }, clear: () => mem.clear() };
g.addEventListener = () => {};
g.removeEventListener = () => {};
g.window = globalThis;
g.document = { hidden: false, addEventListener: () => {}, removeEventListener: () => {} };
export const storage = mem;
