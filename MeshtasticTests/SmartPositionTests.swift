import CoreLocation
import Foundation
import Testing

@testable import Meshtastic

@Suite("Smart position")
@MainActor
struct SmartPositionTests {

	private func fix(accuracy: CLLocationAccuracy, age: TimeInterval = 0) -> CLLocation {
		CLLocation(
			coordinate: CLLocationCoordinate2D(latitude: 43.65, longitude: -79.38),
			altitude: 80,
			horizontalAccuracy: accuracy,
			verticalAccuracy: 10,
			timestamp: Date(timeIntervalSinceNow: -age))
	}

	@Test("Ordinary phone fixes are used", arguments: [5.0, 12.0, 65.0, 100.0])
	func usableFix(accuracy: CLLocationAccuracy) {
		#expect(LocationsHandler().addLocation(fix(accuracy: accuracy), smartPostion: true))
	}

	@Test("Invalid, poor and old fixes are not used")
	func unusableFix() {
		let handler = LocationsHandler()
		#expect(!handler.addLocation(fix(accuracy: -1), smartPostion: true))
		#expect(!handler.addLocation(fix(accuracy: 101), smartPostion: true))
		#expect(!handler.addLocation(fix(accuracy: 10, age: 30), smartPostion: true))
	}
}
