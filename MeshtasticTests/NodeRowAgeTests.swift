import Foundation
import Testing

@testable import Meshtastic

@Suite("Node row age")
struct NodeRowAgeTests {

	private let now = Date(timeIntervalSince1970: 1_800_000_000)

	private func number(secondsAgo: TimeInterval) -> String {
		NodeListItem.shortAge(since: now.addingTimeInterval(-secondsAgo), now: now).filter(\.isNumber)
	}

	@Test func underAMinuteShowsOneMinute() {
		#expect(number(secondsAgo: 5) == "1")
		// Clock skew between the radio and the phone.
		#expect(number(secondsAgo: -30) == "1")
	}

	@Test func showsOneUnitRoundedDown() {
		#expect(number(secondsAgo: 25 * 60 + 50) == "25")
		#expect(number(secondsAgo: 3 * 3600 + 59 * 60) == "3")
		#expect(number(secondsAgo: 2 * 86400 + 20 * 3600) == "2")
	}
}
