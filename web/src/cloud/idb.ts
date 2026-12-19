/** Minimal promise wrapper over one IndexedDB object store ("kv"). */
const DB_NAME = 'karma-cloud';
let dbp: Promise<IDBDatabase> | null = null;

function open(): Promise<IDBDatabase> {
  dbp ??= new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, 1);
    req.onupgradeneeded = () => req.result.createObjectStore('kv');
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbp;
}

function tx<T>(mode: IDBTransactionMode, fn: (s: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  return open().then(db => new Promise<T>((resolve, reject) => {
    const t = db.transaction('kv', mode);
    const req = fn(t.objectStore('kv'));
    t.oncomplete = () => resolve(req.result);
    t.onerror = () => reject(t.error);
    t.onabort = () => reject(t.error);
  }));
}

export const idbGet = <T>(key: string) => tx<T | undefined>('readonly', s => s.get(key) as IDBRequest<T | undefined>);
export const idbSet = (key: string, value: unknown) => tx('readwrite', s => s.put(value, key)).then(() => undefined);
export const idbDel = (key: string) => tx('readwrite', s => s.delete(key)).then(() => undefined);

/** Delete every key starting with a prefix (e.g. all pictures on sign-out). */
export async function idbDelPrefix(prefix: string): Promise<void> {
  const keys = await tx<IDBValidKey[]>('readonly', s => s.getAllKeys());
  for (const k of keys) if (typeof k === 'string' && k.startsWith(prefix)) await idbDel(k);
}
