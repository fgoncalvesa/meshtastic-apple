import CocoaMQTT
import Foundation
import Testing

@testable import Meshtastic

private final class MqttErrorRecorder: MqttClientProxyManagerDelegate {
	var errors: [String] = []

	func onMqttConnected() {}
	func onMqttDisconnected() {}
	func onMqttMessageReceived(message: CocoaMQTTMessage) {}
	func onMqttError(message: String) { errors.append(message) }
}

/// A port outside 0 to 65535 used to crash the app.
@Suite("Server ports")
struct ServerPortTests {

	@Test("A TCP connection refuses a port that doesn't exist", arguments: [-1, 65536, 99999])
	func tcpPortOutOfRange(port: Int) async {
		await #expect(throws: AccessoryError.self) {
			_ = try await TCPConnection(host: "127.0.0.1", port: port)
		}
	}

	@Test("The highest TCP port is accepted")
	func highestTCPPort() async throws {
		_ = try await TCPConnection(host: "127.0.0.1", port: 65535)
	}

	@Test("MQTT reports a port that doesn't exist", arguments: [-1, 0, 65536, 99999])
	func mqttPortOutOfRange(port: Int) {
		let manager = MqttClientProxyManager()
		let recorder = MqttErrorRecorder()
		manager.delegate = recorder

		manager.connect(host: "127.0.0.1", port: port, useSsl: false, node: NodeInfoEntity())

		#expect(recorder.errors.count == 1)
		#expect(manager.mqttClientProxy == nil)
	}
}
