import SwiftUI

struct ContentView: View {
    @ObservedObject var recorder: LocationRecorder
    @AppStorage("flightDetails") private var flightDetails = ""
    @State private var isConfirmingStop = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let problem = recorder.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if recorder.isRecording {
                    currentFix
                } else {
                    TextField("דגם מטוס, מושב, חלון או מעבר", text: $flightDetails)
                        .textFieldStyle(.roundedBorder)
                }
                buttons
                logList
            }
            .padding(.horizontal)
            .navigationTitle("לוג GPS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let url = recorder.fileURL {
                    ShareLink(item: url) { Label("ייצוא הלוג", systemImage: "square.and.arrow.up") }
                }
            }
            .confirmationDialog("לעצור את ההקלטה?", isPresented: $isConfirmingStop, titleVisibility: .visible) {
                Button("עצירה", role: .destructive) { recorder.stop() }
                Button("ביטול", role: .cancel) {}
            }
        }
    }

    private var currentFix: some View {
        VStack(spacing: 4) {
            Text(recorder.lastFix.map(Self.position) ?? "ממתין למיקום ראשון")
                .font(.title3.monospacedDigit().bold())
            if let fix = recorder.lastFix {
                Text(Self.quality(fix)).font(.callout.monospacedDigit())
            }
            Text("עדכון אחרון לפני \(recorder.secondsSinceUpdate) שניות")
                .font(.callout.monospacedDigit())
                .foregroundStyle(recorder.secondsSinceUpdate >= LocationRecorder.gapInterval ? Color.red : Color.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var buttons: some View {
        HStack {
            if recorder.isRecording {
                Button { recorder.requestManually() } label: {
                    Text(recorder.isManualRequestPending ? "ממתין לתשובה…" : "משיכת מיקום עכשיו")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(recorder.isManualRequestPending)

                Button("עצירה", role: .destructive) { isConfirmingStop = true }
                    .buttonStyle(.bordered)
            } else {
                Button { recorder.start(flightDetails: flightDetails) } label: {
                    Text("התחלת הקלטה").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .controlSize(.large)
    }

    private var logList: some View {
        List(recorder.records) { record in
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.title(record)).bold()
                if let fix = record.fix {
                    Text(Self.position(fix))
                    Text(Self.quality(fix))
                    Text("measured \(Self.time(fix.measuredAt))")
                }
                if !record.detail.isEmpty { Text(record.detail) }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(record.event == .gap || record.event == .error ? Color.red : Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listStyle(.plain)
        // Log lines are English and numbers, so they read left to right.
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: - Text

    private static func title(_ record: LogRecord) -> String {
        var parts = [time(record.receivedAt), record.event.rawValue, record.source.rawValue]
        if let changed = record.changed { parts.append("changed: \(changed)") }
        return parts.joined(separator: "  ")
    }

    private static func position(_ fix: LogRecord.Fix) -> String {
        String(format: "%.5f, %.5f", fix.latitude, fix.longitude)
    }

    private static func quality(_ fix: LogRecord.Fix) -> String {
        var parts = [String]()
        if let altitude = fix.altitude { parts.append(String(format: "alt %.0f m", altitude)) }
        if let accuracy = fix.horizontalAccuracy { parts.append(String(format: "±%.0f m", accuracy)) }
        if let speed = fix.speed { parts.append(String(format: "%.0f km/h", speed * 3.6)) }
        return parts.joined(separator: "  ")
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
}
