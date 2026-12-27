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

	private func makeMessage(to user: UserEntity? = nil, sentAt: Date? = Date()) -> MessageEntity {
		let message = MessageEntity()
		context.insert(message)
		message.messageId = 42
		message.messageTimestamp = Int32((sentAt ?? Date()).timeIntervalSince1970)
		message.sentAt = sentAt
		message.toUser = user
		return message
	}

	private func packet(from: Int64) -> MeshPacket {
		var packet = MeshPacket()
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
		#expect(message.timeToResult == 30)

		message.markResending(at: start.addingTimeInterval(100))
		#expect(value("Time to Result", of: message) == "Not reported")
		message.recordResult(.none, from: packet(from: Self.radio), connectedNodeNum: Self.radio, at: start.addingTimeInterval(102.5))
		#expect(message.timeToResult == 2.5)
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
		#expect(message.resultReporter == Self.friend)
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
}
