import Foundation

/// One line in the log. Foundation only, so it does not depend on Core Location.
struct LogRecord: Identifiable {
    enum Event: String {
        case session          // recording started, with flight details
        case location         // a location arrived
        case manualRequest = "manual_request"  // the button was pressed
        case gap              // the delegate has been silent
        case error
        case status           // permission changed
        case stop
    }

    enum Source: String {
        case delegate, manual, app
    }

    struct Fix {
        var measuredAt: Date
        var latitude: Double
        var longitude: Double
        var altitude: Double?            // metres above sea level
        var horizontalAccuracy: Double?  // metres, radius
        var verticalAccuracy: Double?    // metres
        var speed: Double?               // metres per second
        var course: Double?              // degrees from true north

        func isSamePosition(as other: Fix) -> Bool {
            latitude == other.latitude && longitude == other.longitude && altitude == other.altitude
        }
    }

    let id = UUID()
    var event: Event
    var source: Source
    var receivedAt: Date
    var fix: Fix?
    /// Whether latitude, longitude or altitude differ from the previous location line, whatever its source.
    var changed: Bool?
    var detail = ""

    static let csvHeader = "event,source,received_at,measured_at,age_s,changed,latitude,longitude,altitude_m,"
        + "horizontal_accuracy_m,vertical_accuracy_m,speed_mps,course_deg,detail"

    var csvLine: String {
        let fields: [String] = [
            event.rawValue,
            source.rawValue,
            Self.timestamp(receivedAt),
            fix.map { Self.timestamp($0.measuredAt) } ?? "",
            fix.map { Self.number(receivedAt.timeIntervalSince($0.measuredAt), 3) } ?? "",
            changed.map { String($0) } ?? "",
            Self.number(fix?.latitude, 7),
            Self.number(fix?.longitude, 7),
            Self.number(fix?.altitude, 2),
            Self.number(fix?.horizontalAccuracy, 1),
            Self.number(fix?.verticalAccuracy, 1),
            Self.number(fix?.speed, 2),
            Self.number(fix?.course, 1),
            Self.quoted(detail),
        ]
        return fields.joined(separator: ",")
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// UTC, so the log stays consistent when the phone changes time zone.
    static func timestamp(_ date: Date) -> String { isoFormatter.string(from: date) }

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func number(_ value: Double?, _ decimals: Int) -> String {
        guard let value else { return "" }
        return String(format: "%.\(decimals)f", locale: posix, value)
    }

    private static func quoted(_ text: String) -> String {
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
