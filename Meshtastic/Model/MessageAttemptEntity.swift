//
//  MessageAttemptEntity.swift
//  Meshtastic
//
//  SwiftData model for one try at sending a message.
//

import Foundation
import MeshtasticProtobufs
import SwiftData

/// One try at sending a message: the packet that carried it, the connected radio's state at the
/// time, and the result.
///
/// Anything the radio didn't report stays nil.
@Model
final class MessageAttemptEntity {
	var number: Int32 = 1
	/// Nil when it went out under the message's own ID, as the first attempt does. A resend has an
	/// ID of its own, because the radio silently drops a packet from the phone whose ID it has
	/// recently seen. Resends made before this was stored reused the message's ID.
	var packetId: Int64?
	var startedAt: Date?
	/// The connection to the radio didn't take the packet, so it was never sent.
	var handoffFailed: Bool = false
	/// What the user called the test they were running, such as "Attic".
	var testLabel: String?

	// The connected radio when it was sent.
	var connectedNode: Int64?
	var hopLimit: Int32?
	/// False when the radio used its own LoRa settings instead of a preset.
	var usesPreset: Bool?
	var modemPreset: Int32?
	/// When the radio measured the three readings below.
	var metricsTime: Date?
	var channelUtilization: Float?
	var airUtilTx: Float?
	var batteryLevel: Int32?

	// The result.
	/// The connected radio heard a node repeat it, or a node answered it without an error.
	var confirmed: Bool = false
	/// The recipient of a direct message answered it without an error.
	var confirmedByRecipient: Bool = false
	/// When the result reached the app. This and `startedAt` are both on the phone's clock.
	var resultAt: Date?
	/// The code in the result, where 0 is no error. Nil until there is a result.
	var errorCode: Int32?
	/// The node that sent the result.
	var reporter: Int64?
	/// Whether that node was the connected radio.
	var reportedByConnectedNode: Bool?
	// How the connected radio heard the packet with the result.
	var snr: Float?
	var rssi: Int32?
	var hops: Int32?
	/// The last byte of the relay's node number.
	var relayByte: Int32?

	var message: MessageEntity?

	init() {}
}

/// Where a try at sending a message stands.
enum AttemptOutcome: Hashable {
	case delivered
	/// A relay repeated a direct message, but the recipient hasn't confirmed it.
	case relayed
	case waiting
	case failed(code: Int)
	/// The connection to the radio didn't take it.
	case notHandedOver
	/// Nothing came back in time.
	case noResult
}

extension MessageAttemptEntity {
	/// Where the label typed in Delivery Stats is kept until it is cleared.
	static let testLabelKey = "deliveryTestLabel"

	/// Stores the connected radio's settings and latest readings.
	///
	/// - Parameter packetHopLimit: The hop limit the app put on the packet. 0 leaves it to the radio,
	///   which uses its own setting.
	func recordConditions(
		node num: Int64, packetHopLimit: UInt32, context: ModelContext, defaults: UserDefaults = .standard
	) {
		connectedNode = num
		var descriptor = FetchDescriptor<NodeInfoEntity>(predicate: #Predicate { $0.num == num })
		descriptor.fetchLimit = 1
		let radio = (try? context.fetch(descriptor))?.first
		let lora = radio?.loRaConfig
		let limit = packetHopLimit > 0 ? Int32(truncatingIfNeeded: packetHopLimit) : lora?.hopLimit ?? 0
		hopLimit = limit > 0 ? limit : nil
		usesPreset = lora?.usePreset
		modemPreset = lora?.usePreset == true ? lora?.modemPreset : nil
		// Readings that came with the node list have no time and can hold zeros the radio never sent.
		if let metrics = radio?.latestDeviceMetrics, let time = metrics.time {
			metricsTime = time
			channelUtilization = metrics.channelUtilization
			airUtilTx = metrics.airUtilTx
			batteryLevel = metrics.batteryLevel
		}
		let label = defaults.string(forKey: Self.testLabelKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		testLabel = label.isEmpty ? nil : label
	}

	/// Stores the result a routing packet reports.
	///
	/// A direct message can get several: the connected radio's own packet when it hears the message
	/// repeated, then the recipient's answer. The recipient's answer is kept over anything the
	/// connected radio says later, and a confirmation is kept over the radio later giving up.
	func recordResult(_ error: Routing.Error, from packet: MeshPacket, connectedNodeNum: Int64, isDirect: Bool, at date: Date) {
		let isFromConnectedNode = Int64(packet.from) == connectedNodeNum
		let isConfirmation = error == .none
		let isSuperseded = isFromConnectedNode && (confirmedByRecipient || (confirmed && !isConfirmation))
		if isConfirmation {
			confirmed = true
			if isDirect, packet.to != packet.from { confirmedByRecipient = true }
		}
		guard !isSuperseded else { return }

		resultAt = date
		errorCode = Int32(error.rawValue)
		reporter = packet.from == 0 ? nil : Int64(packet.from)
		reportedByConnectedNode = packet.from == 0 ? nil : isFromConnectedNode
		snr = packet.rxSnr == 0 ? nil : packet.rxSnr
		rssi = packet.hasRxRssi && packet.rxRssi != 0 ? packet.rxRssi : nil
		// A starting hop count of 0 means it wasn't sent, so the hops can't be counted. Packets the
		// connected radio makes itself never have one.
		hops = packet.hopStart > 0 && packet.hopStart >= packet.hopLimit
			? Int32(packet.hopStart - packet.hopLimit)
			: nil
		relayByte = packet.relayNode == 0 ? nil : Int32(truncatingIfNeeded: packet.relayNode)
	}

	func outcome(isDirect: Bool, now: Date = Date()) -> AttemptOutcome {
		if confirmedByRecipient || (confirmed && !isDirect) { return .delivered }
		if let errorCode, errorCode != 0, !confirmed || reportedByConnectedNode == false {
			return .failed(code: Int(errorCode))
		}
		if confirmed { return .relayed }
		if handoffFailed { return .notHandedOver }
		guard let startedAt, now.timeIntervalSince(startedAt) <= MessageEntity.sendAckTimeout else { return .noResult }
		return .waiting
	}

	/// Seconds from starting the attempt until its result reached the app.
	var duration: TimeInterval? {
		guard let startedAt, let resultAt, resultAt >= startedAt else { return nil }
		return resultAt.timeIntervalSince(startedAt)
	}

	/// A copy without its message, for importing a backup.
	func copy() -> MessageAttemptEntity {
		let copy = MessageAttemptEntity()
		copy.number = number
		copy.packetId = packetId
		copy.startedAt = startedAt
		copy.handoffFailed = handoffFailed
		copy.testLabel = testLabel
		copy.connectedNode = connectedNode
		copy.hopLimit = hopLimit
		copy.usesPreset = usesPreset
		copy.modemPreset = modemPreset
		copy.metricsTime = metricsTime
		copy.channelUtilization = channelUtilization
		copy.airUtilTx = airUtilTx
		copy.batteryLevel = batteryLevel
		copy.confirmed = confirmed
		copy.confirmedByRecipient = confirmedByRecipient
		copy.resultAt = resultAt
		copy.errorCode = errorCode
		copy.reporter = reporter
		copy.reportedByConnectedNode = reportedByConnectedNode
		copy.snr = snr
		copy.rssi = rssi
		copy.hops = hops
		copy.relayByte = relayByte
		return copy
	}
}

extension MessageEntity {
	var orderedAttempts: [MessageAttemptEntity] {
		attempts.sorted { $0.number < $1.number }
	}

	/// The attempt that decided how the message ended: the first one delivered, or else the latest.
	/// Nil for messages sent before attempts were stored.
	var decidingAttempt: MessageAttemptEntity? {
		let isDirect = toUser != nil
		let attempts = orderedAttempts
		return attempts.first { $0.outcome(isDirect: isDirect) == .delivered } ?? attempts.last
	}

	/// The message that went out in this packet, on any of its attempts.
	static func carried(byPacket packetId: Int64, in context: ModelContext) throws -> MessageEntity? {
		var messages = FetchDescriptor<MessageEntity>(predicate: #Predicate { $0.messageId == packetId })
		messages.fetchLimit = 1
		if let message = try context.fetch(messages).first { return message }
		var attempts = FetchDescriptor<MessageAttemptEntity>(predicate: #Predicate { $0.packetId == packetId })
		attempts.fetchLimit = 1
		return try context.fetch(attempts).first?.message
	}

	/// The ID other nodes most likely know this message by, for replies and reactions to it: the
	/// delivered attempt's, or else the latest one the radio took.
	var packetIdOnMesh: Int64 {
		let isDirect = toUser != nil
		let attempts = orderedAttempts.filter { !$0.handoffFailed }
		let known = attempts.first { $0.outcome(isDirect: isDirect) == .delivered } ?? attempts.last
		return known?.packetId ?? messageId
	}

	/// The attempt a result for this packet belongs to. One that never reached the radio can't have
	/// any. Attempts that shared an ID can't be told apart, so the latest of them gets it.
	func attempt(forPacket packetId: Int64) -> MessageAttemptEntity? {
		orderedAttempts.last { !$0.handoffFailed && ($0.packetId ?? messageId) == packetId }
	}

	/// The latest attempt that reached the radio.
	var latestSentAttempt: MessageAttemptEntity? {
		orderedAttempts.last { !$0.handoffFailed }
	}

	/// How a sent message counts in Delivery Stats. A direct message only a relay confirmed is
	/// pending: nobody reported that it arrived or failed.
	func deliveryOutcome(now: Date = Date()) -> AttemptOutcome {
		let isDirect = toUser != nil
		if let attempt = decidingAttempt { return attempt.outcome(isDirect: isDirect, now: now) }
		if receivedACK { return !isDirect || realACK ? .delivered : .relayed }
		if ackError != 0 { return .failed(code: Int(ackError)) }
		return now.timeIntervalSince(timestamp) > Self.sendAckTimeout ? .noResult : .waiting
	}

	/// Starts another attempt. The message has to be in the context already.
	///
	/// - Parameter packetId: The ID of the packet, when it isn't the message's own.
	@discardableResult
	func addAttempt(isResend: Bool, packetId: Int64? = nil, in context: ModelContext, at date: Date = Date()) -> MessageAttemptEntity {
		// A message from before attempts were stored has gone out at least once.
		let earlier = attempts.map(\.number).max() ?? (isResend ? 1 : 0)
		let attempt = MessageAttemptEntity()
		context.insert(attempt)
		attempt.number = earlier + 1
		attempt.packetId = packetId
		attempt.startedAt = date
		attempt.message = self
		return attempt
	}
}
