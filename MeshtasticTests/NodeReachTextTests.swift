import Foundation
import Testing

@testable import Meshtastic

@Suite("How a node is reached, in words")
@MainActor
struct NodeReachTextTests {
	@Test("Hops are counted in words", arguments: [(1, "1 hop"), (2, "2 hops"), (7, "7 hops")] as [(Int32, String)])
	func hops(count: Int32, expected: String) {
		#expect(NodeListItem.hopsText(count) == expected)
	}

	@Test("A node heard without a relay says so, with its signal")
	func direct() {
		#expect(NodeListItem.directText(.good) == "Direct · \(LoRaSignalStrength.good.description)")
	}

	@Test("Connections use everyday names")
	func connectionNames() {
		#expect(TransportType.allCases.map(\.displayName) == ["Bluetooth", "Wi-Fi", "USB"])
		#expect(TransportType.allCases.map(\.connectedText) == ["Connected over Bluetooth", "Connected over Wi-Fi", "Connected over USB"])
	}

	@Test("Telemetry with no log yet can still be requested")
	func requestsWithoutLog() {
		#expect(TelemetryRequestKind.withoutLog(logged: [], isLinuxNative: false) == [.device, .environment, .airQuality, .power, .localStats])
		#expect(TelemetryRequestKind.withoutLog(logged: [.device, .power], isLinuxNative: true) == [.environment, .airQuality, .localStats, .host])
		#expect(TelemetryRequestKind.withoutLog(logged: Set(TelemetryRequestKind.allCases), isLinuxNative: true).isEmpty)
	}
}
