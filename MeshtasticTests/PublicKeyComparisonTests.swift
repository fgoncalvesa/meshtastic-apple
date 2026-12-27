// PublicKeyComparisonTests.swift
// MeshtasticTests

import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing
@testable import Meshtastic

/// What the key mismatch warning shows for the saved and new public keys.
@Suite("Public key comparison")
struct PublicKeyComparisonTests {
	private let keyA = Data(repeating: 0x11, count: 32)
	private let keyB = Data(repeating: 0xAB, count: 32)
	private let savedAt = Date(timeIntervalSince1970: 1_700_000_000)
	private let newAt = Date(timeIntervalSince1970: 1_760_000_000)

	@Test("both keys valid and different")
	func validAndDifferent() {
		let comparison = PublicKeyComparison(savedKey: keyA, savedAt: savedAt, newKey: keyB, newAt: newAt)

		#expect(comparison.saved.state == .valid)
		#expect(comparison.saved.fingerprint == "02d4 49a3 1fbb 267c")
		#expect(comparison.saved.byteCount == 32)
		#expect(comparison.saved.base64 == keyA.base64EncodedString())
		#expect(comparison.saved.receivedAt == savedAt)
		#expect(comparison.new.state == .valid)
		#expect(comparison.new.fingerprint == "9a2d b2e2 3f15 04cd")
		#expect(comparison.new.byteCount == 32)
		#expect(comparison.new.base64 == keyB.base64EncodedString())
		#expect(comparison.new.receivedAt == newAt)
		#expect(!comparison.keysMatch)
	}

	@Test("both keys valid and identical")
	func validAndIdentical() {
		let comparison = PublicKeyComparison(savedKey: keyA, savedAt: savedAt, newKey: keyA, newAt: newAt)

		#expect(comparison.saved.fingerprint == comparison.new.fingerprint)
		#expect(comparison.keysMatch)
	}

	@Test("one key missing", arguments: [nil, Data()] as [Data?])
	func oneMissing(missing: Data?) {
		let comparison = PublicKeyComparison(savedKey: keyA, savedAt: nil, newKey: missing, newAt: newAt)

		#expect(comparison.saved.state == .valid)
		#expect(comparison.saved.receivedAt == nil)
		#expect(comparison.new.state == .notStored)
		#expect(comparison.new.byteCount == nil)
		#expect(comparison.new.fingerprint == nil)
		#expect(comparison.new.base64 == nil)
		#expect(comparison.new.receivedAt == nil)
		#expect(!comparison.keysMatch)
	}

	@Test("one key with the wrong length", arguments: [1, 31, 33])
	func oneWrongLength(count: Int) {
		let comparison = PublicKeyComparison(
			savedKey: keyA, savedAt: savedAt,
			newKey: Data(repeating: 0x11, count: count), newAt: newAt
		)

		#expect(comparison.new.state == .invalidLength)
		#expect(comparison.new.byteCount == count)
		#expect(comparison.new.fingerprint == nil)
		#expect(comparison.new.base64 == nil)
		#expect(!comparison.keysMatch)
	}

	@Test("two identical keys of the wrong length are not a match")
	func identicalButInvalid() {
		let short = Data(repeating: 0x11, count: 16)
		#expect(!PublicKeyComparison(savedKey: short, savedAt: nil, newKey: short, newAt: nil).keysMatch)
	}
}

@Suite("Node restart estimate")
struct NodeRestartEstimateTests {
	private let now = Date(timeIntervalSince1970: 1_760_000_000)

	@Test("the restart is the report time less the uptime")
	func estimates() {
		let reportedAt = now.addingTimeInterval(-600)
		let estimate = NodeRestartEstimate(uptimeSeconds: 3600, reportedAt: reportedAt, now: now)
		#expect(estimate.uptimeSeconds == 3600)
		#expect(estimate.lastRestart == now.addingTimeInterval(-4200))
	}

	@Test("no uptime means no estimate")
	func noUptime() {
		let estimate = NodeRestartEstimate(uptimeSeconds: nil, reportedAt: now, now: now)
		#expect(estimate.uptimeSeconds == nil)
		#expect(estimate.lastRestart == nil)
	}

	@Test("an uptime with no usable report time gives no restart time")
	func unusableReportTime() {
		for reportedAt in [nil, Date(timeIntervalSince1970: 0), now.addingTimeInterval(86_400)] as [Date?] {
			let estimate = NodeRestartEstimate(uptimeSeconds: 3600, reportedAt: reportedAt, now: now)
			#expect(estimate.uptimeSeconds == 3600)
			#expect(estimate.reportedAt == nil)
			#expect(estimate.lastRestart == nil)
		}
	}
}

/// When each key arrived, and that the new key is kept whichever way it arrives.
@Suite("Public key arrival", .serialized)
@MainActor
struct PublicKeyArrivalTests {
	private let keyA = Data(repeating: 0x11, count: 32)
	private let keyB = Data(repeating: 0xAB, count: 32)

	@Test("each key keeps the time it first arrived")
	func firstArrivalIsKept() {
		let first = Date(timeIntervalSince1970: 1_700_000_000)
		let later = Date(timeIntervalSince1970: 1_760_000_000)
		let user = UserEntity()
		user.storePublicKey(keyA, receivedAt: first)
		user.storePublicKey(keyA, receivedAt: later)
		user.recordRejectedPublicKey(keyB, receivedAt: first)
		user.recordRejectedPublicKey(keyB, receivedAt: later)

		#expect(user.publicKey == keyA)
		#expect(user.publicKeyReceivedAt == first)
		#expect(user.newPublicKey == keyB)
		#expect(user.newPublicKeyReceivedAt == first)
		#expect(!user.keyMatch)
	}

	@Test("a key saved before times were kept stays without one")
	func unknownTimeStaysUnknown() {
		let user = UserEntity()
		user.publicKey = keyA
		user.newPublicKey = keyB
		user.applyInboundPublicKey(keyB, nodeNum: 42)
		#expect(user.publicKeyReceivedAt == nil)
		#expect(user.newPublicKeyReceivedAt == nil)
	}

	private struct StoredKeys {
		let publicKey: Data?
		let newPublicKey: Data?
		let newPublicKeyReceivedAt: Date?
		let keyMatch: Bool
	}

	/// Receives a direct message carrying `packetKey` from a contact whose saved key is `keyA`, and
	/// returns what is stored for that contact afterwards.
	private func senderAfterDirectMessage(packetKey: Data, pkiEncrypted: Bool) async throws -> StoredKeys {
		let container = try ModelContainer(
			for: Schema(MeshtasticSchema.allModels),
			configurations: ModelConfiguration(isStoredInMemoryOnly: true)
		)
		let setup = ModelContext(container)
		for num in [Int64(100), Int64(200)] {
			let node = NodeInfoEntity()
			node.num = num
			setup.insert(node)
			let user = UserEntity()
			user.num = num
			setup.insert(user)
			node.user = user
			if num == 200 {
				user.publicKey = keyA
				user.pkiEncrypted = pkiEncrypted
			}
		}
		try setup.save()

		var data = DataMessage()
		data.portnum = .textMessageApp
		data.payload = Data("hello".utf8)
		var packet = MeshPacket()
		packet.id = 0x00C0_0101
		packet.from = 200
		packet.to = 100
		packet.decoded = data
		packet.pkiEncrypted = true
		packet.publicKey = packetKey
		let mesh = MeshPackets(modelContainer: container)
		await mesh.replaceNotificationScheduler { @MainActor @Sendable _ in }
		await mesh.textMessageAppPacket(packet: packet, wantRangeTestPackets: true, connectedNode: 100, appState: nil)
		await mesh.flushDebouncedSaves()

		let context = ModelContext(container)
		let user = try #require(try context.fetch(FetchDescriptor<UserEntity>(predicate: #Predicate { $0.num == 200 })).first)
		return StoredKeys(
			publicKey: user.publicKey,
			newPublicKey: user.newPublicKey,
			newPublicKeyReceivedAt: user.newPublicKeyReceivedAt,
			keyMatch: user.keyMatch
		)
	}

	@Test("a direct message with a different key saves the new key", arguments: [true, false])
	func directMessageKeepsNewKey(pkiEncrypted: Bool) async throws {
		let stored = try await senderAfterDirectMessage(packetKey: keyB, pkiEncrypted: pkiEncrypted)
		#expect(!stored.keyMatch)
		#expect(stored.publicKey == keyA)
		#expect(stored.newPublicKey == keyB)
		#expect(stored.newPublicKeyReceivedAt != nil)
	}

	@Test("a direct message with the saved key raises no warning", arguments: [true, false])
	func directMessageWithSameKey(pkiEncrypted: Bool) async throws {
		let stored = try await senderAfterDirectMessage(packetKey: keyA, pkiEncrypted: pkiEncrypted)
		#expect(stored.keyMatch)
		#expect(stored.newPublicKey == nil)
	}
}
