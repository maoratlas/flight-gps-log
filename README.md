# Flight GPS log

Records every location update an iPhone gets during a flight, plus forced fetches, as CSV lines.

- `docs/`: the web version, for Safari. Works offline after the first load. Change `VERSION` in `docs/sw.js` with every release.
- `FlightGPSLog/`: the native iOS app (SwiftUI, iOS 16+). It has not run on a device yet.

Logs stay on the phone. Nothing is sent anywhere.
