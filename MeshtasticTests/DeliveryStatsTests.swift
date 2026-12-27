import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing

@testable import Meshtastic

@Suite("Delivery stats")
@MainActor
struct DeliveryStatsTests {

	private let container: ModelContainer
	private let now = Date(timeIntervalSince1970: 1_800_000_000)

	init() throws {
		let schema = Schema(versionedSchema: MeshtasticSchema.current)
		container = try ModelContainer(
			for: schema,
			configurations: ModelConfiguration("DeliveryStatsTests-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true))
	}

	private var context: ModelContext { container.mainContext }

	@discardableResult
	private func add(
		_ id: Int64, ago: TimeInterval = 3600, direct: Bool = false, confirmed: Bool = false, byRecipient: Bool = false,
		error: Int32 = 0
	) -> MessageEntity {
		let message = MessageEntity()
		context.insert(message)
		message.messageId = id
		message.messagePayload = "secret words"
		message.messageTimestamp = Int32(now.addingTimeInterval(-ago).timeIntervalSince1970)
		message.receivedACK = confirmed
		message.realACK = byRecipient
		message.ackError = error
		if direct {
			let user = UserEntity()
			context.insert(user)
			user.num = 0x1000 + id
			message.toUser = user
		}
		return message
	}

	/// Adds an attempt to a message, delivered or failed with an error.
	private func addAttempt(
		to message: MessageEntity, ago: TimeInterval = 3600, error: Int32 = 0, node: Int64? = nil, label: String? = nil
	) {
		let attempt = message.addAttempt(isResend: !message.attempts.isEmpty, in: context, at: now.addingTimeInterval(-ago))
		attempt.confirmed = error == 0
		attempt.errorCode = error
		attempt.resultAt = now.addingTimeInterval(2.5 - ago)
		attempt.connectedNode = node
		attempt.testLabel = label
	}

	private func records() throws -> [DeliveryRecord] {
		try DeliveryRecord.fetchAll(in: context, now: now)
	}

	@Test("There is no success rate without messages")
	func noMessages() throws {
		let stats = DeliveryStats(messages: try records())
		#expect(stats.sent == 0)
		#expect(stats.successRate == nil)
	}

	@Test("Pending messages are left out of the success rate")
	func successRate() throws {
		add(1, ago: 10)
		#expect(DeliveryStats(messages: try records()).successRate == nil)

		add(2, confirmed: true)
		add(3, confirmed: true)
		add(4, confirmed: true)
		add(5, error: 5)
		let stats = DeliveryStats(messages: try records())
		#expect(stats.sent == 5)
		#expect(stats.delivered == 3)
		#expect(stats.failed == 1)
		#expect(stats.pending == 1)
		#expect(stats.successRate == 0.75)
	}

	@Test("Messages and attempts are counted separately")
	func attempts() throws {
		let message = add(1)
		addAttempt(to: message, ago: 7200, error: 5, label: "Attic")
		addAttempt(to: message, label: "East window")
		let all = try records()
		let messages = DeliveryStats(messages: all)
		let attempts = DeliveryStats(attempts: all)
		#expect(messages.delivered == 1)
		#expect(messages.sent == 1)
		#expect(attempts.delivered == 1)
		#expect(attempts.sent == 2)
		#expect(attempts.successRate == 0.5)
		#expect(DeliveryStats.failures(in: all).map(\.outcome) == [.failed(code: 5)])

		let attic = DeliveryStats.filter(all, period: .all, testLabel: "Attic", now: now)
		#expect(DeliveryStats(attempts: attic).failed == 1)
		#expect(DeliveryStats(attempts: attic).sent == 1)
		// The try that worked was somewhere else.
		#expect(DeliveryStats(messages: attic).failed == 1)
		#expect(DeliveryStats(messages: attic).delivered == 0)
	}

	@Test("A direct message is delivered only when its recipient confirms it")
	func directMessages() throws {
		add(1, direct: true, confirmed: true)
		add(2, direct: true, confirmed: true, byRecipient: true)
		let outcomes = Dictionary(uniqueKeysWithValues: try records().map { ($0.messageId, $0.outcome) })
		#expect(outcomes == [1: .relayed, 2: .delivered])
	}

	@Test("Received messages, reactions and admin messages aren't counted")
	func onlySentMessages() throws {
		add(1, confirmed: true)
		add(2).portNum = Int32(PortNum.textMessageApp.rawValue)
		add(3).isEmoji = true
		add(4).admin = true
		#expect(try records().map(\.messageId) == [1])
	}

	@Test("Periods start at midnight")
	func periods() throws {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = try #require(TimeZone(identifier: "America/Toronto"))
		let midnight = calendar.startOfDay(for: now)
		let sinceMidnight = now.timeIntervalSince(midnight)
		add(1, ago: sinceMidnight)
		add(2, ago: sinceMidnight + 1)
		add(3, ago: sinceMidnight + 5 * 86_400)
		add(4, ago: sinceMidnight + 8 * 86_400)
		let all = try records()
		func ids(_ period: DeliveryPeriod) -> [Int64] {
			DeliveryStats.filter(all, period: period, testLabel: nil, now: now, calendar: calendar).map(\.messageId)
		}
		#expect(ids(.today) == [1])
		#expect(ids(.week) == [1, 2, 3])
		#expect(ids(.all) == [1, 2, 3, 4])
	}

	@Test("Messages can be filtered by test label")
	func testLabels() throws {
		addAttempt(to: add(1), label: "Attic")
		addAttempt(to: add(2), label: "East window")
		add(3)
		let attic = DeliveryStats.filter(try records(), period: .all, testLabel: "Attic", now: now)
		#expect(attic.map(\.messageId) == [1])
	}

	@Test("Failures are grouped by error code, most common first")
	func failures() throws {
		add(1, error: 6)
		add(2, error: 5)
		add(3, error: 5)
		add(4) // No result came back in time.
		add(5, confirmed: true)
		let failures = DeliveryStats.failures(in: try records())
		#expect(failures.map(\.outcome) == [.failed(code: 5), .failed(code: 6), .noResult])
		#expect(failures.map(\.count) == [2, 1, 1])
	}

	@Test("The export has every attempt, times in UTC, empty cells for missing values and no message text")
	func csv() throws {
		let message = add(1)
		addAttempt(to: message, ago: 7200, error: 5, node: 0xba0dd5d4, label: "=1+1")
		addAttempt(to: message, node: 0xba0dd5d4, label: "East \"big\" window, open")
		message.orderedAttempts.last?.packetId = 77
		let text = DeliveryStats.csv(try records())
		let lines = text.split(separator: "\n").map(String.init)
		#expect(lines.count == 3)
		let columns = lines[0].split(separator: ",").count
		#expect(lines[1].split(separator: ",", omittingEmptySubsequences: false).count == columns)
		#expect(lines[1].hasPrefix("1,1,1,2027-01-15T06:00:00Z,2027-01-15T06:00:02Z,2.5,channel,0,,!ba0dd5d4,delivered,failed,5,maxRetransmit,,,,,"))
		#expect(lines[1].hasSuffix("\"'=1+1\""))
		#expect(lines[2].hasPrefix("1,2,77,"))
		#expect(lines[2].hasSuffix("\"East \"\"big\"\" window, open\""))
		#expect(!text.contains("secret words"))
	}

	@Test("The test label is saved with new attempts until it is cleared")
	func savesTestLabel() throws {
		let defaults = try #require(UserDefaults(suiteName: "DeliveryStatsTests.\(UUID().uuidString)"))
		func label() -> String? {
			let attempt = MessageAttemptEntity()
			context.insert(attempt)
			attempt.recordConditions(node: 1, packetHopLimit: 0, context: context, defaults: defaults)
			return attempt.testLabel
		}
		#expect(label() == nil)
		defaults.set(" Attic ", forKey: MessageAttemptEntity.testLabelKey)
		#expect(label() == "Attic")
		defaults.set("", forKey: MessageAttemptEntity.testLabelKey)
		#expect(label() == nil)
	}
}
