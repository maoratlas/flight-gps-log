import Combine
import CoreLocation
import Foundation

/// Listens to Core Location and turns everything that happens into log lines.
/// Create it on the main thread: Core Location calls back on the thread that created the managers.
final class LocationRecorder: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isManualRequestPending = false
    @Published private(set) var records: [LogRecord] = []   // newest first, for the screen only
    @Published private(set) var lastFix: LogRecord.Fix?
    @Published private(set) var secondsSinceUpdate = 0
    @Published private(set) var fileURL: URL?
    @Published private(set) var problem: String?

    /// How often a "gap" line is written while the delegate is silent.
    static let gapInterval = 10
    static let manualTimeout: TimeInterval = 30
    private static let maxRecordsOnScreen = 300

    private let streamManager = CLLocationManager()
    private var manualFetch: ManualLocationFetch?   // separate manager and delegate, new for every press
    private let directory: URL
    private var file: LogFile?
    private var timer: Timer?
    private var lastUpdateAt = Date()
    private var lastGapLogged = 0

    init(directory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        self.directory = directory
        super.init()
        streamManager.delegate = self
        streamManager.desiredAccuracy = kCLLocationAccuracyBest
        streamManager.distanceFilter = kCLDistanceFilterNone
        streamManager.activityType = .airborne
        streamManager.pausesLocationUpdatesAutomatically = false
    }

    func start(flightDetails: String, now: Date = Date()) {
        guard !isRecording else { return }
        do {
            let file = try LogFile(directory: directory, startedAt: now)
            self.file = file
            fileURL = file.url
        } catch {
            problem = "לא ניתן ליצור קובץ לוג: \(error.localizedDescription)"
            return
        }
        records = []
        lastFix = nil
        problem = nil
        lastUpdateAt = now
        lastGapLogged = 0
        secondsSinceUpdate = 0
        isRecording = true
        log(LogRecord(event: .session, source: .app, receivedAt: now, detail: flightDetails))

        if streamManager.authorizationStatus == .notDetermined {
            streamManager.requestWhenInUseAuthorization()
        }
        logAuthorization(now: now)
        // Needs the "location" background mode in Info.plist; keeps updates coming with the screen locked.
        streamManager.allowsBackgroundLocationUpdates = true
        streamManager.startUpdatingLocation()

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick(now: Date()) }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop(now: Date = Date()) {
        guard isRecording else { return }
        streamManager.stopUpdatingLocation()
        streamManager.allowsBackgroundLocationUpdates = false
        timer?.invalidate()
        timer = nil
        endManualRequest()
        log(LogRecord(event: .stop, source: .app, receivedAt: now))
        isRecording = false
        file?.close()
        file = nil
    }

    func requestManually(now: Date = Date()) {
        guard isRecording, !isManualRequestPending else { return }
        isManualRequestPending = true
        log(LogRecord(event: .manualRequest, source: .manual, receivedAt: now))
        let fetch = ManualLocationFetch(startedAt: now) { [weak self] result in
            guard let self, self.isManualRequestPending else { return }
            self.endManualRequest()
            switch result {
            case .success(let locations): self.logLocations(locations, source: .manual, now: Date())
            case .failure(let error): self.logError(error, source: .manual)
            }
        }
        manualFetch = fetch
        fetch.start()
    }

    /// Runs every second. Writes a "gap" line when the delegate is silent, so silence shows up in the log.
    func tick(now: Date) {
        guard isRecording else { return }
        secondsSinceUpdate = max(0, Int(now.timeIntervalSince(lastUpdateAt)))
        if secondsSinceUpdate >= lastGapLogged + Self.gapInterval {
            lastGapLogged = secondsSinceUpdate
            log(LogRecord(event: .gap, source: .app, receivedAt: now,
                          detail: "no delegate update for \(secondsSinceUpdate) s"))
        }
        if let fetch = manualFetch, now.timeIntervalSince(fetch.startedAt) >= Self.manualTimeout {
            endManualRequest()
            log(LogRecord(event: .error, source: .manual, receivedAt: now,
                          detail: "no answer within \(Int(Self.manualTimeout)) s"))
        }
    }

    // MARK: - Private

    private func endManualRequest() {
        manualFetch?.cancel()
        manualFetch = nil
        isManualRequestPending = false
    }

    private func logLocations(_ locations: [CLLocation], source: LogRecord.Source, now: Date) {
        // iOS can deliver several locations at once. Each one gets its own line.
        for location in locations {
            let fix = LogRecord.Fix(location)
            let changed = lastFix.map { !fix.isSamePosition(as: $0) } ?? true
            lastFix = fix
            log(LogRecord(event: .location, source: source, receivedAt: now, fix: fix, changed: changed))
        }
    }

    private func logError(_ error: Error, source: LogRecord.Source) {
        let nsError = error as NSError
        let name: String
        switch (error as? CLError)?.code {
        case .locationUnknown: name = "location unknown"
        case .denied: name = "denied"
        case .network: name = "network"
        default: name = nsError.localizedDescription
        }
        log(LogRecord(event: .error, source: source, receivedAt: Date(),
                      detail: "\(name) (\(nsError.domain) \(nsError.code))"))
    }

    private func log(_ record: LogRecord) {
        records.insert(record, at: 0)
        if records.count > Self.maxRecordsOnScreen { records.removeLast() }
        do {
            try file?.append(record)
        } catch {
            problem = "הכתיבה לקובץ נכשלה: \(error.localizedDescription)"
        }
    }

    private func logAuthorization(now: Date) {
        let status: String
        switch streamManager.authorizationStatus {
        case .notDetermined: status = "not determined"
        case .restricted: status = "restricted"
        case .denied: status = "denied"
        case .authorizedAlways: status = "always"
        case .authorizedWhenInUse: status = "when in use"
        @unknown default: status = "unknown"
        }
        let isReduced = streamManager.accuracyAuthorization == .reducedAccuracy
        log(LogRecord(event: .status, source: .app, receivedAt: now,
                      detail: "permission: \(status); accuracy: \(isReduced ? "reduced" : "full")"))

        switch streamManager.authorizationStatus {
        case .denied, .restricted:
            problem = "אין הרשאת מיקום. יש לאשר אותה בהגדרות."
        case .authorizedAlways, .authorizedWhenInUse:
            problem = isReduced ? "״מיקום מדויק״ כבוי. בלעדיו הבדיקה לא אמינה. יש להפעיל אותו בהגדרות." : nil
        default:
            break
        }
    }
}

extension LocationRecorder: CLLocationManagerDelegate {
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRecording else { return }
        let now = Date()
        lastUpdateAt = now
        lastGapLogged = 0
        secondsSinceUpdate = 0
        logLocations(locations, source: .delegate, now: now)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard isRecording else { return }
        logError(error, source: .delegate)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard isRecording else { return }
        logAuthorization(now: Date())
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default: break
        }
    }
}

private extension LogRecord.Fix {
    /// Core Location marks a missing value with a negative number; the log leaves it empty.
    init(_ location: CLLocation) {
        let hasAltitude = location.verticalAccuracy > 0
        self.init(
            measuredAt: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            altitude: hasAltitude ? location.altitude : nil,
            horizontalAccuracy: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil,
            verticalAccuracy: hasAltitude ? location.verticalAccuracy : nil,
            speed: location.speed >= 0 ? location.speed : nil,
            course: location.course >= 0 ? location.course : nil)
    }
}
