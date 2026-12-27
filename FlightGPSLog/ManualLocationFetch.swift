import CoreLocation
import Foundation

/// One forced location fetch, for one button press.
/// It has its own location manager and its own delegate, so it shares nothing with the regular subscription.
/// Create it on the main thread and keep a reference until it answers.
final class ManualLocationFetch: NSObject, CLLocationManagerDelegate {
    let startedAt: Date
    private let manager = CLLocationManager()
    private let completion: (Result<[CLLocation], Error>) -> Void

    init(startedAt: Date, completion: @escaping (Result<[CLLocation], Error>) -> Void) {
        self.startedAt = startedAt
        self.completion = completion
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() { manager.requestLocation() }

    func cancel() {
        manager.delegate = nil
        manager.stopUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        completion(.success(locations))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        completion(.failure(error))
    }
}
