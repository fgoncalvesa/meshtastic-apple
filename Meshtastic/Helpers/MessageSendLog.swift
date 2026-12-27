import Foundation
import MeshtasticProtobufs
import Observation
import OSLog

/// One thing that happened to a sent message on its way out.
struct MessageSendEvent: Codable, Equatable {
	enum Kind: Codable, Equatable {
		/// The app started handing the message to the radio over this connection.
		case sending(transport: String)
		/// The connection took the message.
		case handedOver
		/// The connection didn't take it.
		case sendFailed(error: String)
		/// The radio put it in its outgoing queue.
		case queued(free: UInt32, total: UInt32)
		/// The radio didn't put it in its outgoing queue.
		case refused(code: Int32)
		/// A node confirmed it.
		case confirmed(from: UInt32)
		/// A node, or the radio itself, reported a routing error.
		case rejected(code: Int, from: UInt32)
		/// The app lost the radio while it was still waiting for an answer.
		case disconnected
	}

	var date: Date
	var kind: Kind
	/// The packet it happened to, which tells attempts apart. Nil for a lost connection, and for
	/// events saved before resends had packet IDs of their own.
	var packetId: Int64?

	/// - Parameter ownNode: The radio the message was sent from. A confirmation from it only means
	///   that it heard another node repeat the message.
	func text(ownNode: Int64?) -> String {
		switch kind {
		case .sending(let transport):
			let connection = TransportType(rawValue: transport)?.displayName ?? transport
			return String(localized: "Sending to your radio over \(connection)", comment: "Message details: %@ is Bluetooth, Wi-Fi or USB")
		case .handedOver:
			return String(localized: "Handed to your radio", comment: "Message details")
		case .sendFailed(let error):
			return String(localized: "Couldn't hand it to your radio: \(error)", comment: "Message details: %@ is the error")
		case .queued(let free, let total):
			return String(localized: "Your radio queued it (\(Int(free)) of \(Int(total)) places free)", comment: "Message details: free places in the radio's outgoing queue")
		case .refused(let code):
			return String(localized: "Your radio refused it (code \(Int(code)))", comment: "Message details: the radio's error number")
		case .confirmed(let from) where Int64(from) == ownNode:
			return String(localized: "Your radio heard another node repeat this message. Relay not identified.", comment: "Message details")
		case .confirmed(let from):
			return String(localized: "Confirmed by \(from.toHex())", comment: "Message details: %@ is a node ID")
		case .rejected(let code, let from):
			let reason = RoutingError(rawValue: code)?.display ?? "Unknown".localized
			return String(localized: "\(reason), reported by \(from.toHex()) (code \(code))", comment: "Message details: the error, the node that reported it and the error number")
		case .disconnected:
			return String(localized: "Lost the connection to your radio", comment: "Message details")
		}
	}

	/// Whether nothing more is expected after this event.
	fileprivate var endsAttempt: Bool {
		switch kind {
		case .sendFailed, .refused, .confirmed, .rejected, .disconnected: return true
		case .sending, .handedOver, .queued: return false
		}
	}
}

/// What happened to recently sent messages, for the message details screen. It holds message ids
/// and events, never message text, and keeps the last `maximumMessages` messages.
@MainActor @Observable
final class MessageSendLog {
	static let shared = MessageSendLog()
	static let maximumMessages = 100
	static let maximumEventsPerMessage = 40

	private struct Entry: Codable {
		var messageId: Int64
		var events: [MessageSendEvent]

		func isAbout(packet packetId: Int64) -> Bool {
			messageId == packetId || events.contains { $0.packetId == packetId }
		}
	}

	private static let storageKey = "messageSendLog"
	@ObservationIgnored private let defaults: UserDefaults
	/// Oldest first.
	private var entries: [Entry]

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		entries = defaults.data(forKey: Self.storageKey)
			.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
	}

	func events(for messageId: Int64) -> [MessageSendEvent] {
		entries.first { $0.messageId == messageId }?.events ?? []
	}

	/// Starts following a message, or a new attempt at one.
	///
	/// - Parameter packetId: The ID of the packet, when it isn't the message's own.
	func begin(_ messageId: Int64, packetId: Int64? = nil, transport: TransportType?, at date: Date = Date()) {
		var entry = Entry(messageId: messageId, events: [])
		if let index = entries.firstIndex(where: { $0.messageId == messageId }) {
			entry = entries.remove(at: index)
		}
		entry.events.append(MessageSendEvent(date: date, kind: .sending(transport: transport?.rawValue ?? "?"), packetId: packetId ?? messageId))
		entries.append(entry)
		entries.removeFirst(max(0, entries.count - Self.maximumMessages))
		save()
	}

	/// Adds an event about a packet to the message it carried. Anything else, such as an answer to
	/// an admin message, is ignored.
	func add(_ kind: MessageSendEvent.Kind, to packetId: Int64, at date: Date = Date()) {
		guard let index = entries.firstIndex(where: { $0.isAbout(packet: packetId) }),
			  entries[index].events.count < Self.maximumEventsPerMessage else { return }
		entries[index].events.append(MessageSendEvent(date: date, kind: kind, packetId: packetId))
		save()
	}

	func recordQueueStatus(_ status: QueueStatus) {
		// Heartbeat answers have no packet id.
		guard status.meshPacketID != 0 else { return }
		add(status.res == 0 ? .queued(free: status.free, total: status.maxlen) : .refused(code: status.res),
			to: Int64(status.meshPacketID))
	}

	func recordRouting(_ packet: MeshPacket) {
		let packetId = Int64(packet.decoded.requestID)
		guard entries.contains(where: { $0.isAbout(packet: packetId) }),
			  let routing = try? Routing(serializedBytes: packet.decoded.payload) else { return }
		add(routing.errorReason == .none
			? .confirmed(from: packet.from)
			: .rejected(code: routing.errorReason.rawValue, from: packet.from),
			to: packetId)
	}

	/// Notes the lost connection on every message still waiting for an answer.
	func recordDisconnect(at date: Date = Date()) {
		var changed = false
		for index in entries.indices {
			let attempt = Self.lastAttempt(in: entries[index].events)
			guard let start = attempt.first?.date,
				  date.timeIntervalSince(start) < MessageEntity.sendAckTimeout,
				  !attempt.contains(where: \.endsAttempt) else { continue }
			entries[index].events.append(MessageSendEvent(date: date, kind: .disconnected))
			changed = true
		}
		if changed { save() }
	}

	private func save() {
		do {
			defaults.set(try JSONEncoder().encode(entries), forKey: Self.storageKey)
		} catch {
			Logger.data.error("Could not save the message send log: \(error.localizedDescription, privacy: .public)")
		}
	}

	// MARK: - Reading an attempt

	/// The events from the latest time the message was sent, without late answers to earlier ones.
	nonisolated static func lastAttempt(in events: [MessageSendEvent]) -> [MessageSendEvent] {
		guard let start = events.lastIndex(where: { if case .sending = $0.kind { true } else { false } }) else { return events }
		let packetId = events[start].packetId
		return events[start...].filter { $0.packetId == nil || packetId == nil || $0.packetId == packetId }
	}

	/// Why a message has no confirmation, as far as the app can tell. Nil when the radio or the
	/// mesh reported the reason, because the message's own status already says it.
	nonisolated static func explanation(for events: [MessageSendEvent]) -> String? {
		var connectionLost = false
		var reachedRadio = false
		for event in lastAttempt(in: events) {
			switch event.kind {
			case .confirmed, .rejected:
				return nil
			case .sendFailed:
				return String(localized: "The app couldn't hand this message to your radio, so it wasn't sent.")
			case .refused(let code):
				return String(localized: "Your radio got this message but refused to send it (code \(Int(code))).")
			case .disconnected:
				connectionLost = true
			case .queued, .handedOver:
				reachedRadio = true
			case .sending:
				break
			}
		}
		if connectionLost {
			return String(localized: "The app lost its connection to your radio before an answer came back. The message may still have been sent.")
		}
		if reachedRadio {
			return String(localized: "Your radio got this message, but no answer came back to this app. The message may still have been sent. If another app is connected to the same radio, it may have received the answer instead.")
		}
		return nil
	}
}
