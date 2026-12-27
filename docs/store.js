// The log on the phone. Every record is its own IndexedDB transaction, so a reload loses nothing already written.

let opening;
function database() {
  opening ??= new Promise((resolve, reject) => {
    const request = indexedDB.open("flight-gps-log", 1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore("sessions", { keyPath: "id" });
      request.result.createObjectStore("records", { autoIncrement: true }).createIndex("session", "session");
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
  return opening;
}

async function run(storeName, mode, action) {
  const db = await database();
  return new Promise((resolve, reject) => {
    const transaction = db.transaction(storeName, mode);
    const request = action(transaction.objectStore(storeName));
    transaction.oncomplete = () => resolve(request.result);
    transaction.onerror = transaction.onabort = () => reject(transaction.error);
  });
}

/** A session is { id: start time in ms, details, active }. */
export const saveSession = (session) => run("sessions", "readwrite", (s) => s.put(session));
export const allSessions = () => run("sessions", "readonly", (s) => s.getAll());
export const addRecord = (record) => run("records", "readwrite", (s) => s.add(record));
export const recordsOf = (sessionId) => run("records", "readonly", (s) => s.index("session").getAll(sessionId));
