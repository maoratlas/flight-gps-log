import SwiftUI

@main
struct FlightGPSLogApp: App {
    @StateObject private var recorder = LocationRecorder()

    var body: some Scene {
        WindowGroup {
            ContentView(recorder: recorder)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}
