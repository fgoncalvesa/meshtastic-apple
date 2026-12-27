import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing

@testable import Meshtastic

@Suite("Delivery results")
@MainActor
struct DeliveryResultTests {

	private static let radio: Int64 = 0xba0dd5d4
	private static let friend: Int64 = 0x1234565a
	private let container: ModelContainer

	init() throws {
		let schema = Schema(versionedSchema: MeshtasticSchema.current)
		container = try ModelContainer(
			for: schema,
			configurations: ModelConfiguration("DeliveryResultTests-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true))
	}

	private var context: ModelContext { container.mainContext }

	private func makeUser(_ num: Int64, name: String?) -> UserEntity {
		let user = UserEntity()
		context.insert(user)
		user.num = num
		user.longName = name
		return user
	}

	/// - Parameter sentAt: Nil makes a message from before attempts were stored.
	private func makeMessage(to user: UserEntity? = nil, sentAt: Date? = Date()) -> MessageEntity {
		let message = MessageEntity()
		context.insert(message)
		message.messageId = 42
		message.messageTimestamp = Int32((sentAt ?? Date()).timeIntervalSince1970)
		message.toUser = user
		if let sentAt { message.addAttempt(isResend: false, in: context, at: sentAt) }
		return message
	}

	private func packet(from: Int64, answering id: UInt32 = 42) -> MeshPacket {
		var packet = MeshPacket()
		packet.decoded.requestID = id
		packet.from = UInt32(from)
		packet.to = UInt32(Self.radio)
		return packet
	}

	private func value(_ label: String, of message: MessageEntity) -> String? {
		MessageDetails.resultRows(for: message, context: context).first { $0.label == label }?.value
	}

	@Test("Every error code in the protobuf has a name and an explanation")
	func errorCodes() {
		for error in Routing.Error.allCases {
			let code = MessageDetails.errorCode(error.rawValue)
			#expect(RoutingError(rawValue: error.rawValue) != nil, "\(error) is missing from RoutingError")
			#expect(code.name == String(describing: error))
			#expect(!code.explanation.isEmpty)
		}
		#expect(MessageDetails.errorCode(5).explanation
			== "Your radio retried but heard no confirmation. The message may still have been received.")
	}

	@Test("An error code the app doesn't know says so")
	func unknownErrorCode() {
		let code = MessageDetails.errorCode(250)
		#expect(code.name == "unknown")
		#expect(code.explanation.contains("doesn't know"))
	}

	@Test("A result from the connected radio is reported by this radio")
	func localReporter() {
		let message = makeMessage()
		message.recordResult(.maxRetransmit, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(value("Reported By", of: message) == "This radio")
		#expect(value("Error Code", of: message) == "5 (maxRetransmit)")
	}

	@Test("A result from another node shows its name and ID")
	func remoteReporter() {
		let friend = makeUser(Self.friend, name: "Hilltop")
		let message = makeMessage(to: friend)
		message.recordResult(.none, from: packet(from: Self.friend), connectedNodeNum: Self.radio)
		#expect(value("Reported By", of: message) == "Hilltop (!1234565a)")
		#expect(message.realACK)
	}

	@Test("A node without a name shows only its ID")
	func unnamedReporter() {
		let message = makeMessage()
		message.recordResult(.noChannel, from: packet(from: Self.friend), connectedNodeNum: Self.radio)
		#expect(value("Reported By", of: message) == "!1234565a")
	}

	@Test("Anything missing says it wasn't reported")
	func missingValues() {
		let waiting = MessageDetails.resultRows(for: makeMessage(), context: context)
		#expect(waiting.allSatisfy { $0.value == "Not reported" && $0.detail == nil })

		// A message confirmed before the app stored the reporter and the exact times.
		let old = makeMessage(sentAt: nil)
		old.receivedACK = true
		old.ackTimestamp = 1_700_000_000
		#expect(value("Reported By", of: old) == "Not reported")
		#expect(value("Time to Result", of: old) == "Not reported")
		#expect(value("Final Status Time", of: old) != "Not reported")
	}

	@Test("The time to a result is counted from the latest attempt")
	func timeToResult() {
		let start = Date(timeIntervalSince1970: 1_800_000_000)
		let message = makeMessage(sentAt: start)
		message.recordResult(.maxRetransmit, from: packet(from: Self.radio), connectedNodeNum: Self.radio, at: start.addingTimeInterval(30))
		#expect(value("Time to Result", of: message) == "30.0 seconds")

		message.markResending(at: start.addingTimeInterval(100))
		message.addAttempt(isResend: true, in: context, at: start.addingTimeInterval(100))
		#expect(value("Time to Result", of: message) == "Not reported")
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio, at: start.addingTimeInterval(102.5))
		#expect(value("Time to Result", of: message) == "2.5 seconds")

		let attempts = message.orderedAttempts
		#expect(attempts.map(\.number) == [1, 2])
		#expect(attempts.map { $0.outcome(isDirect: false) } == [.failed(code: 5), .delivered])
		let rows = MessageDetails.attemptRows(for: attempts[0], of: message)
		#expect(rows.map(\.label) == ["Packet ID", "Started", "Result", "Duration"])
		#expect(rows[0].value == "42")
		#expect(rows[2].value == "Failed: 5 (maxRetransmit)")
		#expect(rows[3].value == "30.0 seconds")
	}

	@Test("The recipient's answer replaces the radio's, and not the other way round")
	func recipientAnswerWins() {
		let friend = makeUser(Self.friend, name: "Hilltop")
		let message = makeMessage(to: friend)
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(!message.realACK)
		message.recordResult(.none, from: packet(from: Self.friend), connectedNodeNum: Self.radio)
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(message.realACK)
		#expect(message.decidingAttempt?.reporter == Self.friend)
	}

	@Test("A radio giving up doesn't undo a confirmation")
	func confirmationIsKept() {
		let message = makeMessage()
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		message.recordResult(.maxRetransmit, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(message.receivedACK)
		#expect(message.ackError == 0)
	}

	@Test("An error from the recipient isn't shown as delivered")
	func recipientError() {
		let friend = makeUser(Self.friend, name: "Hilltop")
		let message = makeMessage(to: friend)
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		message.recordResult(.pkiUnknownPubkey, from: packet(from: Self.friend), connectedNodeNum: Self.radio)
		#expect(!message.realACK)
		#expect(message.deliveryStatus(isDirectMessage: true).text == RoutingError.pkiUnknownPubkey.display)
	}

	private func signal(_ label: String, of message: MessageEntity) -> String? {
		MessageDetails.signalRows(for: message, context: context).first { $0.label == label }?.value
	}

	@Test("The result's signal, hops and relay are kept")
	func signalValues() {
		let message = makeMessage()
		var answer = packet(from: Self.friend)
		answer.rxSnr = 6.25
		answer.rxRssi = -91
		answer.hopStart = 3
		answer.hopLimit = 1
		answer.relayNode = 0x7c
		message.recordResult(.none, from: answer, connectedNodeNum: Self.radio)
		#expect(signal("SNR", of: message) == "6.25 dB")
		#expect(signal("RSSI", of: message) == "-91 dBm")
		#expect(signal("Hops", of: message) == "2")
		#expect(signal("Relay Node", of: message) == "0x7C")
		#expect(signal("Possible Relays", of: message) == "No known node matches")
	}

	@Test("A signal value of 0 or a missing one wasn't reported")
	func missingSignalValues() {
		let message = makeMessage()
		var answer = packet(from: Self.radio)
		answer.rxRssi = 0
		message.recordResult(.none, from: answer, connectedNodeNum: Self.radio)
		let rows = MessageDetails.signalRows(for: message, context: context)
		#expect(rows.count == 5)
		#expect(rows.allSatisfy { $0.value == "Not reported" })
	}

	@Test("An answer heard straight from its sender took 0 hops")
	func directAnswer() {
		let message = makeMessage()
		var answer = packet(from: Self.friend)
		answer.hopStart = 3
		answer.hopLimit = 3
		message.recordResult(.none, from: answer, connectedNodeNum: Self.radio)
		#expect(signal("Hops", of: message) == "0")
	}

	@Test("Every known node that matches the relay byte is listed")
	func severalPossibleRelays() {
		_ = makeUser(0x1111115a, name: "Attic")
		_ = makeUser(0x2222225a, name: "Barn")
		_ = makeUser(0x3333335a, name: nil)
		_ = makeUser(0x4444445b, name: "Cabin")
		_ = makeUser(0x5555555a, name: "The connected radio")
		let message = makeMessage()
		message.orderedAttempts.first?.connectedNode = 0x5555555a
		var answer = packet(from: Self.radio)
		answer.relayNode = 0x5a
		message.recordResult(.none, from: answer, connectedNodeNum: Self.radio)
		let relays = signal("Possible Relays", of: message)?.split(separator: "\n").map(String.init) ?? []
		#expect(Set(relays) == ["Attic (!1111115a)", "Barn (!2222225a)", "!3333335a"])
	}

	@Test("Relay bytes match the way the firmware makes them")
	func relayByte() throws {
		#expect(RelayByte(0) == nil)
		let relay = try #require(RelayByte(0xff))
		#expect(relay.matches(0x123456ff))
		#expect(relay.matches(0x12345600))
		#expect(!relay.matches(0x123456fe))
	}

	private func makeRadio() -> NodeInfoEntity {
		let node = NodeInfoEntity()
		context.insert(node)
		node.num = Self.radio
		let lora = LoRaConfigEntity()
		context.insert(lora)
		lora.usePreset = true
		lora.modemPreset = Int32(ModemPresets.longFast.rawValue)
		lora.hopLimit = 3
		node.loRaConfig = lora
		return node
	}

	private func addMetrics(at time: Date?, channelUtilization: Float?, airUtilTx: Float?, batteryLevel: Int32?) {
		let metrics = TelemetryEntity()
		context.insert(metrics)
		metrics.nodeNum = Self.radio
		metrics.metricsType = 0
		metrics.time = time
		metrics.channelUtilization = channelUtilization
		metrics.airUtilTx = airUtilTx
		metrics.batteryLevel = batteryLevel
	}

	private func condition(_ label: String, of message: MessageEntity) -> String? {
		MessageDetails.conditionRows(for: message, context: context).first { $0.label == label }?.value
	}

	@Test("The radio's settings and latest readings are kept with an attempt")
	func sendConditions() throws {
		let now = Date(timeIntervalSince1970: 1_800_000_000)
		_ = makeRadio()
		addMetrics(at: now.addingTimeInterval(-3600), channelUtilization: 40, airUtilTx: 9, batteryLevel: 20)
		addMetrics(at: now.addingTimeInterval(-90), channelUtilization: 12.5, airUtilTx: nil, batteryLevel: 87)
		let message = makeMessage(sentAt: now)
		let attempt = try #require(message.orderedAttempts.first)
		attempt.recordConditions(node: Self.radio, packetHopLimit: 0, context: context, defaults: try makeDefaults())

		#expect(attempt.modemPreset == Int32(ModemPresets.longFast.rawValue))
		#expect(attempt.connectedNode == Self.radio)
		#expect(condition("Hop Limit When Sent", of: message) == "3")
		#expect(condition("Channel Utilization", of: message)?.hasPrefix("12") == true)
		#expect(condition("Airtime", of: message) == "Not reported")
		#expect(condition("Battery", of: message) == "87%")
		#expect(condition("Age of Readings", of: message)?.contains("1 minute") == true)

		// The app sets a higher limit itself for a far node.
		attempt.recordConditions(node: Self.radio, packetHopLimit: 5, context: context, defaults: try makeDefaults())
		#expect(attempt.hopLimit == 5)
	}

	@Test("Readings without a time and radios without settings aren't reported")
	func missingConditions() throws {
		addMetrics(at: nil, channelUtilization: 0, airUtilTx: 0, batteryLevel: 0)
		let message = makeMessage()
		message.orderedAttempts.first?
			.recordConditions(node: Self.radio, packetHopLimit: 0, context: context, defaults: try makeDefaults())
		let unreported = MessageDetails.conditionRows(for: message, context: context).filter { $0.value == "Not reported" }
		#expect(unreported.count == 6)
		#expect(condition("Connected Node", of: message) == Self.radio.toHex())

		let old = MessageDetails.conditionRows(for: makeMessage(sentAt: nil), context: context)
		#expect(old.allSatisfy { $0.value == "Not reported" })
	}

	@Test("A result goes to the last attempt that reached the radio")
	func failedHandoff() {
		let message = makeMessage()
		message.addAttempt(isResend: true, in: context).handoffFailed = true
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(message.orderedAttempts.map { $0.outcome(isDirect: false) } == [.delivered, .notHandedOver])
	}

	@Test("A late answer belongs to the try it is about")
	func lateAnswers() throws {
		let message = makeMessage()
		message.markResending()
		message.addAttempt(isResend: true, packetId: 77, in: context)
		#expect(message.packetIdOnMesh == 77)

		// The radio giving up on the first try doesn't fail the one that is still out.
		message.recordResult(.maxRetransmit, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(message.ackError == 0)
		#expect(message.orderedAttempts.map { $0.outcome(isDirect: false) } == [.failed(code: 5), .waiting])

		// A confirmation of the first try does deliver the message.
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio)
		#expect(message.receivedACK)
		#expect(message.orderedAttempts.map { $0.outcome(isDirect: false) } == [.delivered, .waiting])
		#expect(message.packetIdOnMesh == 42)

		message.recordResult(.maxRetransmit, from: packet(from: Self.radio, answering: 77), connectedNodeNum: Self.radio)
		#expect(message.receivedACK)
		#expect(message.ackError == 0)
		#expect(message.deliveryOutcome() == .delivered)

		let rows = MessageDetails.attemptRows(for: try #require(message.orderedAttempts.last), of: message)
		#expect(rows.first?.value == "77")
	}

	@Test("A message is found by the packet of any of its tries")
	func findsByPacket() throws {
		let message = makeMessage()
		message.addAttempt(isResend: true, packetId: 77, in: context)
		#expect(try MessageEntity.carried(byPacket: 42, in: context) === message)
		#expect(try MessageEntity.carried(byPacket: 77, in: context) === message)
		#expect(try MessageEntity.carried(byPacket: 78, in: context) == nil)
	}

	@Test("Resending a message from before attempts were stored starts at attempt 2")
	func resendOldMessage() {
		let message = makeMessage(sentAt: nil)
		#expect(message.addAttempt(isResend: true, in: context).number == 2)
	}

	private func makeDefaults() throws -> UserDefaults {
		try #require(UserDefaults(suiteName: "DeliveryResultTests.\(UUID().uuidString)"))
	}
}
