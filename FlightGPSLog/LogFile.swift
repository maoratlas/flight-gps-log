import Foundation

/// A CSV file that is written line by line, so a crash or a dead battery loses at most the last line.
final class LogFile {
    let url: URL
    private let handle: FileHandle

    init(directory: URL, startedAt: Date) throws {
        let name = "flight-log-" + LogRecord.timestamp(startedAt).replacingOccurrences(of: ":", with: "-") + ".csv"
        url = directory.appendingPathComponent(name)
        try Data((LogRecord.csvHeader + "\n").utf8).write(to: url, options: .withoutOverwriting)
        #if os(iOS)
        // Keeps the file writable while the phone is locked.
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func append(_ record: LogRecord) throws {
        try handle.write(contentsOf: Data((record.csvLine + "\n").utf8))
    }

    func close() { try? handle.close() }
}
