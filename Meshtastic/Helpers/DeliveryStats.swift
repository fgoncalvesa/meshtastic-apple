import Foundation
import SwiftData

enum DeliveryOutcome: String {
	case delivered
	case failed
	case pending
}

/// One sent message as Delivery Stats counts it. It never holds the text of the message.
struct DeliveryRecord {
	var messageId: Int64
	var date: Date
	var isDirect: Bool
	var channel: Int32
	var recipient: Int64?
	/// The radio that was connected when it was sent.
	var node: Int64?
	var outcome: DeliveryOutcome
	/// Nil when no result came back.
	var errorCode: Int?
	var reporter: Int64?
	var timeToResult: TimeInterval?
	var snr: Float?
	var rssi: Int32?
	var hops: Int32?
	var relay: RelayByte?
	var conditions: SendConditions

	init(_ message: MessageEntity, now: Date = Date()) {
		let hasResult = message.hasResult
		messageId = message.messageId
		date = message.timestamp
		isDirect = message.toUser != nil
		channel = message.channel
		recipient = message.toUser?.num
		conditions = SendConditions(of: message)
		// A message is always sent as the connected radio, so older messages have it too.
		node = conditions.node ?? message.fromUser?.num
		outcome = message.deliveryOutcome(now: now)
		errorCode = hasResult ? Int(message.ackError) : nil
		reporter = hasResult ? message.resultReporter : nil
		timeToResult = hasResult ? message.timeToResult : nil
		snr = hasResult && message.ackSNR != 0 ? message.ackSNR : nil
		rssi = hasResult ? message.resultRSSI : nil
		hops = hasResult ? message.resultHops : nil
		relay = hasResult ? RelayByte(message.relayNode) : nil
	}

	/// Every message sent from this app, newest first. Reactions and admin messages are left out.
	static func fetchAll(in context: ModelContext, now: Date = Date()) throws -> [DeliveryRecord] {
		// Only received messages store the port they came in on.
		let descriptor = FetchDescriptor<MessageEntity>(
			predicate: #Predicate { $0.portNum == 0 && !$0.admin && !$0.isEmoji },
			sortBy: [SortDescriptor(\.messageTimestamp, order: .reverse)])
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

struct DeliveryStats: Equatable {
	private(set) var sent = 0
	private(set) var delivered = 0
	private(set) var failed = 0
	private(set) var pending = 0

	init(_ records: some Sequence<DeliveryRecord>) {
		for record in records {
			sent += 1
			switch record.outcome {
			case .delivered: delivered += 1
			case .failed: failed += 1
			case .pending: pending += 1
			}
		}
	}

	/// The share of finished messages that were delivered. Nil when none have finished.
	var successRate: Double? {
		let finished = delivered + failed
		return finished == 0 ? nil : Double(delivered) / Double(finished)
	}

	static func filter(
		_ records: [DeliveryRecord], period: DeliveryPeriod, testLabel: String?,
		now: Date = Date(), calendar: Calendar = .current
	) -> [DeliveryRecord] {
		let start = period.start(now: now, calendar: calendar)
		return records.filter { record in
			(start.map { record.date >= $0 } ?? true)
				&& (testLabel == nil || record.conditions.testLabel == testLabel)
		}
	}

	/// How many messages failed with each error code, most common first. Nil counts the ones no
	/// result came back for.
	static func failures(in records: [DeliveryRecord]) -> [(code: Int?, count: Int)] {
		Dictionary(grouping: records.filter { $0.outcome == .failed }, by: \.errorCode)
			.map { (code: $0.key, count: $0.value.count) }
			.sorted { ($1.count, $0.code ?? .max) < ($0.count, $1.code ?? .max) }
	}

	// MARK: - Export

	/// One row for each message. Anything the radio didn't report is empty, and the text of the
	/// message is left out.
	static func csv(_ records: [DeliveryRecord]) -> String {
		let header = [
			"Message ID", "Sent", "Type", "Channel", "To", "Connected Node", "Status", "Error Code", "Error Name",
			"Reported By", "Seconds to Result", "SNR", "RSSI", "Hops", "Relay Byte", "Modem Preset", "Hop Limit",
			"Channel Utilization", "Airtime", "Battery", "Readings Taken", "Test Label"
		]
		let rows = records.map { record -> [String] in
			let conditions = record.conditions
			let preset = conditions.usesPreset == false ? "custom" : conditions.modemPreset.map { preset in
				ModemPresets(rawValue: Int(preset)).map { String(describing: $0) } ?? String(preset)
			}
			return [
				String(record.messageId),
				record.date.formatted(.iso8601),
				record.isDirect ? "direct" : "channel",
				record.isDirect ? "" : String(record.channel),
				record.recipient?.toHex() ?? "",
				record.node?.toHex() ?? "",
				record.outcome.rawValue,
				text(record.errorCode),
				record.errorCode.map { MessageDetails.errorCode($0).name } ?? "",
				record.reporter?.toHex() ?? "",
				record.timeToResult.map { String(format: "%.1f", $0) } ?? "",
				text(record.snr),
				text(record.rssi),
				text(record.hops),
				record.relay?.description ?? "",
				preset ?? "",
				text(conditions.hopLimit),
				text(conditions.channelUtilization),
				text(conditions.airUtilTx),
				text(conditions.batteryLevel),
				conditions.metricsTime?.formatted(.iso8601) ?? "",
				field(conditions.testLabel ?? "")
			]
		}
		return ([header] + rows).map { $0.joined(separator: ",") }.joined(separator: "\n")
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
