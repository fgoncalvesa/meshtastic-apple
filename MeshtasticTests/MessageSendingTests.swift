import Foundation
import Testing

@testable import Meshtastic

@Suite("Message sending")
struct MessageSendingTests {
	@Test("The remaining space shows only once a message is nearly full", arguments: [
		(0, nil), (159, nil), (160, 40), (199, 1), (200, 0), (220, 0)
	] as [(Int, Int?)])
	func remainingSpace(totalBytes: Int, expected: Int?) {
		#expect(TextMessageSize.remainingToShow(totalBytes: totalBytes, maxbytes: 200) == expected)
	}

	@Test("A failed send says when no radio is connected")
	func failureText() {
		let offline = MessageSendFailure.text(isConnected: false)
		#expect(offline.contains("No radio is connected"))
		#expect(MessageSendFailure.text(isConnected: true) != offline)
	}
}
