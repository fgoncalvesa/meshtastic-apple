import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing

@testable import Meshtastic

@Suite("Message send log")
@MainActor
struct MessageSendLogTests {

	private func makeDefaults() throws -> UserDefaults {
		try #require(UserDefaults(suiteName: "MessageSendLogTests.\(UUID().uuidString)"))
	}

	private func routingPacket(answering id: UInt32, error: Routing.Error) throws -> MeshPacket {
		var routing = Routing()
		routing.errorReason = error
		var data = DataMessage()
		data.portnum = .routingApp
		data.requestID = id
		data.payload = try routing.serializedData()
		var packet = MeshPacket()
		packet.from = 0xba0dd5d4
		packet.decoded = data
		return packet
	}

	@Test("Radio answers are kept with the message they are about")
	func recordsAnswers() throws {
		let log = MessageSendLog(defaults: try makeDefaults())
		log.begin(42, transport: .ble)
		log.add(.handedOver, to: 42)

		var queue = QueueStatus()
		queue.free = 15
		queue.maxlen = 16
		queue.meshPacketID = 42
		log.recordQueueStatus(queue)
		log.recordRouting(try routingPacket(answering: 42, error: .maxRetransmit))
		// An answer to something else, such as an admin message.
		log.recordRouting(try routingPacket(answering: 7, error: .none))

		#expect(log.events(for: 42).map(\.kind) == [
			.sending(transport: "BLE"), .handedOver, .queued(free: 15, total: 16),
			.rejected(code: RoutingError.maxRetransmit.rawValue, from: 0xba0dd5d4)
		])
		#expect(log.events(for: 7).isEmpty)
	}

	@Test("The history is still there after the app restarts")
	func persists() throws {
		let defaults = try makeDefaults()
		MessageSendLog(defaults: defaults).begin(42, transport: .tcp)
		#expect(MessageSendLog(defaults: defaults).events(for: 42).count == 1)
	}

	@Test("Only the latest messages are kept")
	func dropsOldMessages() throws {
		let log = MessageSendLog(defaults: try makeDefaults())
		for id in 1...Int64(MessageSendLog.maximumMessages + 1) { log.begin(id, transport: .ble) }
		#expect(log.events(for: 1).isEmpty)
		#expect(!log.events(for: 2).isEmpty)
	}

	@Test("A lost connection is noted only on messages still waiting")
	func disconnect() throws {
		let log = MessageSendLog(defaults: try makeDefaults())
		let now = Date()
		log.begin(1, transport: .ble, at: now.addingTimeInterval(-10))
		log.begin(2, transport: .ble, at: now.addingTimeInterval(-10))
		log.add(.confirmed(from: 5), to: 2)
		log.begin(3, transport: .ble, at: now.addingTimeInterval(-3600))

		log.recordDisconnect(at: now)

		#expect(log.events(for: 1).last?.kind == .disconnected)
		#expect(log.events(for: 2).last?.kind == .confirmed(from: 5))
		#expect(log.events(for: 3).count == 1)
	}

	@Test("The explanation follows the latest attempt")
	func explanation() {
		func explain(_ kinds: MessageSendEvent.Kind...) -> String? {
			MessageSendLog.explanation(for: kinds.map { MessageSendEvent(date: Date(), kind: $0) })
		}
		let sending = MessageSendEvent.Kind.sending(transport: "BLE")

		#expect(explain() == nil)
		#expect(explain(sending, .sendFailed(error: "x"))?.contains("wasn't sent") == true)
		#expect(explain(sending, .handedOver, .refused(code: 33))?.contains("33") == true)
		#expect(explain(sending, .handedOver, .disconnected)?.contains("lost its connection") == true)
		#expect(explain(sending, .handedOver, .queued(free: 1, total: 2))?.contains("no answer came back") == true)
		#expect(explain(sending, .handedOver, .rejected(code: 5, from: 1)) == nil)
		// A failure from an earlier try doesn't explain this one.
		#expect(explain(sending, .sendFailed(error: "x"), sending, .handedOver)?.contains("no answer came back") == true)
	}

	@Test("The copied report leaves out the message text")
	func report() throws {
		let schema = Schema(versionedSchema: MeshtasticSchema.current)
		let container = try ModelContainer(
			for: schema,
			configurations: ModelConfiguration("MessageSendLogTests-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true))
		let message = MessageEntity()
		message.messageId = 42
		message.messagePayload = "secret words"
		message.ackError = Int32(RoutingError.noChannel.rawValue)

		let text = MessageDetails.report(
			status: "Not delivered", explanation: "Why", events: [], ownNode: nil, attempts: [], rows: MessageDetails.resultRows(for: message, context: container.mainContext) + MessageDetails.messageRows(for: message))

		#expect(text.contains("42"))
		#expect(text.contains("6 (noChannel)"))
		#expect(!text.contains("secret words"))
	}

	@Test("A confirmation from your own radio only means it heard a repeat")
	func ownRadioConfirmation() {
		let event = MessageSendEvent(date: Date(), kind: .confirmed(from: 0xba0dd5d4))
		#expect(event.text(ownNode: 0xba0dd5d4)
			== "Your radio heard another node repeat this message. Relay not identified.")
		#expect(event.text(ownNode: 7) == "Confirmed by !ba0dd5d4")
	}

	@Test("A resend's packet is followed with its message, and late answers to earlier tries stay apart")
	func resendPacket() throws {
		let log = MessageSendLog(defaults: try makeDefaults())
		log.begin(42, transport: .ble)
		log.begin(42, packetId: 77, transport: .ble)
		log.add(.handedOver, to: 77)
		log.recordRouting(try routingPacket(answering: 42, error: .maxRetransmit))

		let events = log.events(for: 42)
		#expect(events.count == 4)
		#expect(MessageSendLog.lastAttempt(in: events).map(\.kind) == [.sending(transport: "BLE"), .handedOver])

		log.recordRouting(try routingPacket(answering: 77, error: .none))
		#expect(MessageSendLog.lastAttempt(in: log.events(for: 42)).last?.kind == .confirmed(from: 0xba0dd5d4))
	}

	@Test("History saved before resends had packet IDs can still be read")
	func readsOldHistory() throws {
		let old = Data(#"[{"date":0,"kind":{"handedOver":{}}}]"#.utf8)
		let events = try JSONDecoder().decode([MessageSendEvent].self, from: old)
		#expect(events.map(\.kind) == [.handedOver])
		#expect(events.first?.packetId == nil)
	}
}
