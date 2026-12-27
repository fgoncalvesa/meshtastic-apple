import Foundation
import SwiftData

/// One try at sending a message, as Delivery Stats counts it.
struct DeliveryAttempt {
	/// Nil for a message sent before attempts were stored.
	var number: Int32?
	var packetId: Int64
	var startedAt: Date
	var outcome: AttemptOutcome
	/// The radio that was connected when it was sent.
	var node: Int64?
	var testLabel: String?
	var errorCode: Int32?
	var reporter: Int64?
	var resultAt: Date?
	var duration: TimeInterval?
	var snr: Float?
	var rssi: Int32?
	var hops: Int32?
	var relay: RelayByte?
	var usesPreset: Bool?
	var modemPreset: Int32?
	var hopLimit: Int32?
	var metricsTime: Date?
	var channelUtilization: Float?
	var airUtilTx: Float?
	var batteryLevel: Int32?

	init(_ attempt: MessageAttemptEntity, of message: MessageEntity, now: Date) {
		number = attempt.number
		packetId = attempt.packetId ?? message.messageId
		startedAt = attempt.startedAt ?? message.timestamp
		outcome = attempt.outcome(isDirect: message.toUser != nil, now: now)
		node = attempt.connectedNode
		testLabel = attempt.testLabel
		errorCode = attempt.errorCode
		reporter = attempt.reporter
		resultAt = attempt.resultAt
		duration = attempt.duration
		snr = attempt.snr
		rssi = attempt.rssi
		hops = attempt.hops
		relay = attempt.relayByte.flatMap { RelayByte(Int64($0)) }
		usesPreset = attempt.usesPreset
		modemPreset = attempt.modemPreset
		hopLimit = attempt.hopLimit
		metricsTime = attempt.metricsTime
		channelUtilization = attempt.channelUtilization
		airUtilTx = attempt.airUtilTx
		batteryLevel = attempt.batteryLevel
	}

	/// The last attempt at a message sent before attempts were stored. Only its result was kept.
	init(lastOf message: MessageEntity, now: Date) {
		let hasResult = message.receivedACK || message.ackError != 0
		packetId = message.messageId
		startedAt = message.timestamp
		outcome = message.deliveryOutcome(now: now)
		// A message is always sent as the connected radio.
		node = message.fromUser?.num
		errorCode = hasResult ? message.ackError : nil
		snr = hasResult && message.ackSNR != 0 ? message.ackSNR : nil
		relay = hasResult ? RelayByte(message.relayNode) : nil
	}
}

/// One sent message as Delivery Stats counts it. It never holds the text of the message.
struct DeliveryRecord {
	var messageId: Int64
	var isDirect: Bool
	var channel: Int32
	var recipient: Int64?
	/// Oldest first, and never empty. Filters leave only the attempts that match.
	var attempts: [DeliveryAttempt]

	/// Delivered if any of the attempts was, or else how the latest one stands.
	var outcome: AttemptOutcome {
		attempts.contains { $0.outcome == .delivered } ? .delivered : attempts.last?.outcome ?? .noResult
	}

	init(_ message: MessageEntity, now: Date = Date()) {
		messageId = message.messageId
		isDirect = message.toUser != nil
		channel = message.channel
		recipient = message.toUser?.num
		attempts = message.orderedAttempts.map { DeliveryAttempt($0, of: message, now: now) }
		if attempts.isEmpty { attempts = [DeliveryAttempt(lastOf: message, now: now)] }
	}

	/// Every message sent from this app, newest first. Reactions and admin messages are left out.
	static func fetchAll(in context: ModelContext, now: Date = Date()) throws -> [DeliveryRecord] {
		// Only received messages store the port they came in on.
		var descriptor = FetchDescriptor<MessageEntity>(
			predicate: #Predicate { $0.portNum == 0 && !$0.admin && !$0.isEmoji },
			sortBy: [SortDescriptor(\.messageTimestamp, order: .reverse)])
		descriptor.relationshipKeyPathsForPrefetching = [\.attempts]
		return try context.fetch(descriptor).map { DeliveryRecord($0, now: now) }
	}
}

enum DeliveryPeriod: CaseIterable, Identifiable {
	case today
	case week
	case all

	var id: Self { self }

	var title: String {
		switch self {
		case .today: return String(localized: "Today", comment: "Delivery stats period")
		case .week: return String(localized: "7 Days", comment: "Delivery stats period")
		case .all: return String(localized: "All Time", comment: "Delivery stats period")
		}
	}

	/// The earliest time that counts. Seven days are today and the six days before it.
	func start(now: Date = Date(), calendar: Calendar = .current) -> Date? {
		let today = calendar.startOfDay(for: now)
		switch self {
		case .today: return today
		case .week: return calendar.date(byAdding: .day, value: -6, to: today)
		case .all: return nil
		}
	}
}

/// A count of messages, or of attempts at sending them.
struct DeliveryStats: Equatable {
	private(set) var sent = 0
	private(set) var delivered = 0
	private(set) var failed = 0
	private(set) var pending = 0

	init(_ outcomes: some Sequence<AttemptOutcome>) {
		for outcome in outcomes {
			sent += 1
			switch outcome {
			case .delivered: delivered += 1
			case .failed, .notHandedOver, .noResult: failed += 1
			case .relayed, .waiting: pending += 1
			}
		}
	}

	init(messages records: [DeliveryRecord]) {
		self.init(records.map(\.outcome))
	}

	init(attempts records: [DeliveryRecord]) {
		self.init(records.flatMap(\.attempts).map(\.outcome))
	}

	/// The share of finished messages or attempts that were delivered. Nil when none have finished.
	var successRate: Double? {
		let finished = delivered + failed
		return finished == 0 ? nil : Double(delivered) / Double(finished)
	}

	/// The attempts that match, and the messages they belong to.
	static func filter(_ records: [DeliveryRecord], where matches: (DeliveryAttempt) -> Bool) -> [DeliveryRecord] {
		records.compactMap { record in
			var record = record
			record.attempts = record.attempts.filter(matches)
			return record.attempts.isEmpty ? nil : record
		}
	}

	static func filter(
		_ records: [DeliveryRecord], period: DeliveryPeriod, testLabel: String?,
		now: Date = Date(), calendar: Calendar = .current
	) -> [DeliveryRecord] {
		let start = period.start(now: now, calendar: calendar)
		return filter(records) { attempt in
			(start.map { attempt.startedAt >= $0 } ?? true)
				&& (testLabel == nil || attempt.testLabel == testLabel)
		}
	}

	/// How many attempts failed in each way, most common first.
	static func failures(in records: [DeliveryRecord]) -> [(outcome: AttemptOutcome, count: Int)] {
		func code(_ outcome: AttemptOutcome) -> Int {
			if case .failed(let code) = outcome { return code }
			return outcome == .notHandedOver ? .max - 1 : .max
		}
		let failed = records.flatMap(\.attempts).map(\.outcome).filter { DeliveryStats([$0]).failed == 1 }
		return Dictionary(grouping: failed) { $0 }
			.map { (outcome: $0.key, count: $0.value.count) }
			.sorted { ($1.count, code($0.outcome)) < ($0.count, code($1.outcome)) }
	}

	// MARK: - Export

	/// One row for each attempt, with times in UTC. Anything the radio didn't report is empty, and
	/// the text of the message is left out.
	static func csv(_ records: [DeliveryRecord]) -> String {
		let header = [
			"Message ID", "Attempt", "Packet ID", "Started (UTC)", "Result At (UTC)", "Seconds to Result", "Type", "Channel", "To",
			"Connected Node", "Message Status", "Attempt Status", "Error Code", "Error Name", "Reported By",
			"SNR", "RSSI", "Hops", "Relay Byte", "Modem Preset", "Hop Limit",
			"Channel Utilization", "Airtime", "Battery", "Readings Taken (UTC)", "Test Label"
		]
		let rows = records.flatMap { record in
			record.attempts.map { attempt -> [String] in
				let preset = attempt.usesPreset == false ? "custom" : attempt.modemPreset.map { preset in
					ModemPresets(rawValue: Int(preset)).map { String(describing: $0) } ?? String(preset)
				}
				return [
					String(record.messageId),
					text(attempt.number),
					String(attempt.packetId),
					attempt.startedAt.formatted(.iso8601),
					attempt.resultAt?.formatted(.iso8601) ?? "",
					attempt.duration.map { String(format: "%.1f", $0) } ?? "",
					record.isDirect ? "direct" : "channel",
					record.isDirect ? "" : String(record.channel),
					record.recipient?.toHex() ?? "",
					attempt.node?.toHex() ?? "",
					status(record.outcome),
					status(attempt.outcome),
					text(attempt.errorCode),
					attempt.errorCode.map { MessageDetails.errorCode(Int($0)).name } ?? "",
					attempt.reporter?.toHex() ?? "",
					text(attempt.snr),
					text(attempt.rssi),
					text(attempt.hops),
					attempt.relay?.description ?? "",
					preset ?? "",
					text(attempt.hopLimit),
					text(attempt.channelUtilization),
					text(attempt.airUtilTx),
					text(attempt.batteryLevel),
					attempt.metricsTime?.formatted(.iso8601) ?? "",
					field(attempt.testLabel ?? "")
				]
			}
		}
		return ([header] + rows).map { $0.joined(separator: ",") }.joined(separator: "\n")
	}

	private static func status(_ outcome: AttemptOutcome) -> String {
		let stats = DeliveryStats([outcome])
		return stats.delivered == 1 ? "delivered" : stats.failed == 1 ? "failed" : "pending"
	}

	private static func text(_ value: (some CustomStringConvertible)?) -> String {
		value.map { $0.description } ?? ""
	}

	/// Quotes text the user typed, and stops a spreadsheet from running it as a formula.
	private static func field(_ text: String) -> String {
		guard let first = text.first else { return "" }
		let safe = "=+-@".contains(first) ? "'" + text : text
		return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
	}
}
