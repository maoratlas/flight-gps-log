import { CSV_HEADER, csvLine, fixFrom, hasChanged } from "./record.js";
import { addRecord, allSessions, recordsOf, saveSession } from "./store.js";

const VERSION = "2";               // keep the same as VERSION in sw.js
const GAP_SECONDS = 10;            // a "gap" line for every 10 silent seconds
const RESUBSCRIBE_SECONDS = 300;   // renew the subscription after 5 silent minutes
const MANUAL_TIMEOUT_MS = 30_000;
const ROWS_ON_SCREEN = 100;
const DOUBLE_TAP_MS = 400;
const PEEK_MS = 2000;

const $ = (id) => document.getElementById(id);

let session = null;
let watchId = null;
let ticker = null;
let previousFix = null;
let lastUpdateAt = 0;
let lastSubscribedAt = 0;
let loggedGap = 0;
let recordCount = 0;
let wakeLock = null;
let isDark = false;
let undrawnRecords = [];           // rows that arrived while the screen was black

// ---------- Recording ----------

async function start() {
  const now = Date.now();
  const next = { id: now, details: $("details").value.trim(), active: true };
  try {
    await saveSession(next);
  } catch (error) {
    showProblem(`לא ניתן לשמור לוג במכשיר: ${error?.message ?? error}`);
    return;
  }
  navigator.storage?.persist?.().catch(() => {});
  session = next;
  previousFix = null;
  recordCount = 0;
  $("log").replaceChildren();
  $("position").textContent = "–";
  $("quality").textContent = "";
  showProblem("");
  log({ event: "session", source: "app", receivedAt: now, detail: next.details });
  log({ event: "status", source: "app", receivedAt: now, detail: `v${VERSION} ${navigator.userAgent}` });
  beginListening();
}

/** After a reload in the middle of a recording, carry on with the same log. */
async function resume(active) {
  const records = await recordsOf(active.id);
  session = active;
  recordCount = records.length;
  previousFix = records.findLast((r) => r.fix)?.fix ?? null;
  for (const record of records.slice(-ROWS_ON_SCREEN)) showRecord(record);
  if (previousFix) showFix(previousFix);
  log({ event: "status", source: "app", receivedAt: Date.now(), detail: "page reloaded, recording continues" });
  beginListening();
}

function beginListening() {
  lastUpdateAt = Date.now();
  loggedGap = 0;
  $("setup").hidden = $("saved").hidden = true;
  $("live").hidden = $("log-section").hidden = false;
  subscribe();
  ticker = setInterval(tick, 1000);
  keepScreenOn();
  tick();
}

async function stop() {
  navigator.geolocation.clearWatch(watchId);
  clearInterval(ticker);
  const finished = session;
  await log({ event: "stop", source: "app", receivedAt: Date.now() });
  session = null;
  wakeLock?.release().catch(() => {});
  wakeLock = null;
  await saveSession({ ...finished, active: false }).catch((error) => showProblem(String(error)));
  $("live").hidden = true;
  $("setup").hidden = false;
  $("manual").disabled = false;
  await showSessions();
}

function subscribe() {
  if (watchId !== null) navigator.geolocation.clearWatch(watchId);
  lastSubscribedAt = Date.now();
  watchId = navigator.geolocation.watchPosition(
    (position) => {
      if (!session) return;
      lastUpdateAt = Date.now();
      loggedGap = 0;
      logPosition(position, "delegate");
      tick();
    },
    (error) => logError(error, "delegate"),
    { enableHighAccuracy: true, maximumAge: 0 },
  );
}

function requestManually() {
  const requestedFor = session;
  const finish = (action) => {
    if (session !== requestedFor) return;
    $("manual").disabled = false;
    $("manual").textContent = "משיכת מיקום עכשיו";
    action();
  };
  $("manual").disabled = true;
  $("manual").textContent = "ממתין לתשובה…";
  log({ event: "manual_request", source: "manual", receivedAt: Date.now() });
  navigator.geolocation.getCurrentPosition(
    (position) => finish(() => logPosition(position, "manual")),
    (error) => finish(() => logError(error, "manual")),
    { enableHighAccuracy: true, maximumAge: 0, timeout: MANUAL_TIMEOUT_MS },
  );
}

/** Runs every second: shows how long the subscription has been silent, and puts the silence in the log. */
function tick() {
  if (!session) return;
  const now = Date.now();
  const silent = Math.max(0, Math.floor((now - lastUpdateAt) / 1000));
  if (!isDark) {
    $("silence").textContent = `עדכון אחרון לפני ${silent} שניות`;
    $("silence").className = silent >= GAP_SECONDS ? "bad" : "";
  }
  if (silent >= loggedGap + GAP_SECONDS) {
    loggedGap = silent;
    log({ event: "gap", source: "app", receivedAt: now, detail: `no delegate update for ${silent} s` });
  }
  if (silent >= RESUBSCRIBE_SECONDS && now - lastSubscribedAt >= RESUBSCRIBE_SECONDS * 1000) {
    log({ event: "status", source: "app", receivedAt: now, detail: "subscription renewed after silence" });
    subscribe();
  }
}

function logPosition(position, source) {
  const fix = fixFrom(position);
  const changed = hasChanged(fix, previousFix);
  previousFix = fix;
  showFix(fix);
  log({ event: "location", source, receivedAt: Date.now(), fix, changed });
}

function logError(error, source) {
  if (!session) return;
  const name = { 1: "permission denied", 2: "position unavailable", 3: "timeout" }[error.code] ?? "unknown";
  log({ event: "error", source, receivedAt: Date.now(), detail: `${name}: ${error.message}` });
  if (error.code === 1) {
    showProblem("אין הרשאת מיקום. יש לאשר מיקום מדויק לאתר בהגדרות, ואז לטעון את הדף מחדש.");
  }
}

async function log(record) {
  record.session = session.id;
  recordCount += 1;
  showRecord(record);
  try {
    await addRecord(record);
  } catch (error) {
    showProblem(`השמירה ללוג נכשלה: ${error?.message ?? error}`);
  }
}

// ---------- Screen and page state ----------

async function keepScreenOn() {
  let isOn = false;
  try {
    wakeLock = await navigator.wakeLock.request("screen");
    isOn = true;
    wakeLock.addEventListener("release", () => showScreenState(false));
  } catch { /* shown on screen below */ }
  showScreenState(isOn);
}

function showScreenState(isOn) {
  $("screen").textContent = isOn ? "המסך יישאר דלוק" : "המסך עלול להיכבות. יש להגדיר נעילה אוטומטית ל״אף פעם״.";
  $("screen").className = isOn ? "good" : "bad";
}

document.addEventListener("visibilitychange", () => {
  if (!session) return;
  const isVisible = document.visibilityState === "visible";
  log({ event: "status", source: "app", receivedAt: Date.now(), detail: isVisible ? "page visible" : "page hidden" });
  if (isVisible) {
    keepScreenOn();
    subscribe();   // Safari pauses location while the page is hidden
  }
});

function showProblem(text) {
  $("problem").textContent = text;
  $("problem").hidden = !text;
}

function quality(fix) {
  const parts = [];
  if (fix.altitude !== null) parts.push(`alt ${Math.round(fix.altitude)} m`);
  if (fix.accuracy !== null) parts.push(`±${Math.round(fix.accuracy)} m`);
  if (fix.speed !== null) parts.push(`${Math.round(fix.speed * 3.6)} km/h`);
  return parts.join("  ");
}

const coordinates = (fix) => `${fix.latitude.toFixed(5)}, ${fix.longitude.toFixed(5)}`;
const clock = (ms) => new Date(ms).toLocaleTimeString("en-GB") + "." + String(Math.floor(ms % 1000)).padStart(3, "0");

function showFix(fix) {
  if (isDark) return;
  $("position").textContent = coordinates(fix);
  $("quality").textContent = quality(fix);
}

function showRecord(record) {
  if (isDark) {
    undrawnRecords.push(record);
    if (undrawnRecords.length > ROWS_ON_SCREEN) undrawnRecords.shift();
    return;
  }
  const lines = [`${clock(record.receivedAt)}  ${record.event}  ${record.source}`];
  if (record.fix) {
    lines[0] += `  changed: ${record.changed}`;
    lines.push(`${coordinates(record.fix)}  ${quality(record.fix)}`, `measured ${clock(record.fix.measuredAt)}`);
  }
  if (record.detail) lines.push(record.detail);
  const item = document.createElement("li");
  if (record.event === "gap" || record.event === "error") item.className = "bad";
  for (const line of lines) {
    const row = document.createElement("div");
    row.textContent = line;
    item.append(row);
  }
  $("log").prepend(item);
  while ($("log").children.length > ROWS_ON_SCREEN) $("log").lastElementChild.remove();
  $("count").textContent = `(${recordCount} שורות)`;
}

// ---------- Black screen: recording goes on, nothing is drawn ----------

let lastTapAt = 0;
let peekTimer = null;

function enterDark() {
  log({ event: "status", source: "app", receivedAt: Date.now(), detail: "black screen on" });
  isDark = true;
  lastTapAt = 0;
  $("peek").textContent = "";
  $("black").hidden = false;
  document.body.classList.add("is-dark");
}

function exitDark() {
  isDark = false;
  clearTimeout(peekTimer);
  $("black").hidden = true;
  document.body.classList.remove("is-dark");
  undrawnRecords.forEach(showRecord);
  undrawnRecords = [];
  if (previousFix) showFix(previousFix);
  tick();
  log({ event: "status", source: "app", receivedAt: Date.now(), detail: "black screen off" });
}

/** One tap shows for two seconds that the recording is alive. Two quick taps leave the black screen. */
function tapDark() {
  const now = Date.now();
  if (now - lastTapAt <= DOUBLE_TAP_MS) {
    exitDark();
    return;
  }
  lastTapAt = now;
  const lines = [`${recordCount} שורות`, `עדכון אחרון לפני ${Math.max(0, Math.floor((now - lastUpdateAt) / 1000))} שניות`];
  if (!$("problem").hidden) lines.push($("problem").textContent);
  if ($("screen").className === "bad") lines.push($("screen").textContent);
  $("peek").textContent = lines.join("\n");
  clearTimeout(peekTimer);
  peekTimer = setTimeout(() => { $("peek").textContent = ""; }, PEEK_MS);
}

// ---------- Saved recordings and export ----------

async function showSessions() {
  const sessions = (await allSessions()).filter((s) => !s.active).reverse();
  $("saved").hidden = sessions.length === 0;
  $("sessions").replaceChildren(...sessions.map((saved) => {
    const item = document.createElement("li");
    const details = document.createElement("small");
    details.textContent = saved.details;
    const button = document.createElement("button");
    button.textContent = "ייצוא CSV";
    let file = null;
    button.addEventListener("click", async () => {
      try {
        file ??= await csvFile(saved);
        await exportFile(file);
        button.textContent = "ייצוא CSV";
      } catch (error) {
        if (error.name === "AbortError") return;   // the share sheet was closed
        // Reading a long log can outlast the tap that Safari requires for sharing. The file is ready now.
        if (error.name === "NotAllowedError") button.textContent = "הקובץ מוכן, יש ללחוץ שוב";
        else showProblem(`הייצוא נכשל: ${error.message}`);
      }
    });
    item.append(new Date(saved.id).toLocaleString("he-IL"), details, button);
    return item;
  }));
}

async function csvFile(saved) {
  const records = await recordsOf(saved.id);
  const text = [CSV_HEADER, ...records.map(csvLine)].join("\n") + "\n";
  const name = `flight-log-${new Date(saved.id).toISOString().replaceAll(":", "-")}.csv`;
  return new File([text], name, { type: "text/csv" });
}

async function exportFile(file) {
  if (navigator.canShare?.({ files: [file] })) {
    await navigator.share({ files: [file] });
    return;
  }
  const link = document.createElement("a");
  link.href = URL.createObjectURL(file);
  link.download = file.name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}

// ---------- Start-up ----------

async function prepareOffline() {
  try {
    await navigator.serviceWorker.register("sw.js");
    await navigator.serviceWorker.ready;   // the worker is active only after every file is stored
    $("offline").textContent = "מוכן לעבודה בלי אינטרנט";
    $("offline").className = "good";
  } catch (error) {
    $("offline").textContent = "לא מוכן לעבודה בלי אינטרנט";
    $("offline").className = "bad";
  }
}

let stopArmedUntil = 0;
$("start").addEventListener("click", start);
$("manual").addEventListener("click", requestManually);
$("dark").addEventListener("click", enterDark);
$("black").addEventListener("click", tapDark);
$("stop").addEventListener("click", () => {
  if (Date.now() < stopArmedUntil) {
    stopArmedUntil = 0;
    $("stop").textContent = "עצירה";
    stop();
    return;
  }
  stopArmedUntil = Date.now() + 4000;
  $("stop").textContent = "לחיצה נוספת תעצור את ההקלטה";
  setTimeout(() => { if (Date.now() >= stopArmedUntil) $("stop").textContent = "עצירה"; }, 4100);
});

$("version").textContent = `גרסה ${VERSION}`;
prepareOffline();
try {
  const active = (await allSessions()).find((s) => s.active);
  if (active) await resume(active);
  else await showSessions();
} catch (error) {
  showProblem(`לא ניתן לקרוא את הלוג השמור: ${error?.message ?? error}`);
}
