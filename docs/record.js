// A log record and its CSV form. No browser APIs here.

export const CSV_HEADER = "event,source,received_at,measured_at,age_s,changed,latitude,longitude,altitude_m,"
  + "horizontal_accuracy_m,vertical_accuracy_m,speed_mps,course_deg,detail";

export function fixFrom(position) {
  const c = position.coords;
  const number = (value) => (Number.isFinite(value) ? value : null);
  return {
    measuredAt: position.timestamp,
    latitude: c.latitude,
    longitude: c.longitude,
    altitude: number(c.altitude),
    accuracy: number(c.accuracy),
    altitudeAccuracy: number(c.altitudeAccuracy),
    speed: number(c.speed),
    course: number(c.heading),
  };
}

/** Whether latitude, longitude or altitude differ from the previous location line, whatever its source. */
export function hasChanged(fix, previous) {
  return !previous || fix.latitude !== previous.latitude || fix.longitude !== previous.longitude
    || fix.altitude !== previous.altitude;
}

export function csvLine(record) {
  const f = record.fix;
  const fixed = (value, digits) => (value == null ? "" : value.toFixed(digits));
  return [
    record.event,
    record.source,
    new Date(record.receivedAt).toISOString(),
    f ? new Date(f.measuredAt).toISOString() : "",
    f ? fixed((record.receivedAt - f.measuredAt) / 1000, 3) : "",
    record.changed == null ? "" : String(record.changed),
    fixed(f?.latitude, 7),
    fixed(f?.longitude, 7),
    fixed(f?.altitude, 2),
    fixed(f?.accuracy, 1),
    fixed(f?.altitudeAccuracy, 1),
    fixed(f?.speed, 2),
    fixed(f?.course, 1),
    quoted(record.detail ?? ""),
  ].join(",");
}

function quoted(text) {
  return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}
