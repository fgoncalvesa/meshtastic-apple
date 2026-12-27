//
//  FavoriteBatteryAlertTests.swift
//  MeshtasticTests
//

import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing
@testable import Meshtastic

@Suite("Favorite battery alert rule")
struct FavoriteBatteryAlertRuleTests {

	@Test func alertsOnceWhenTheLevelIsReached() {
		let first = FavoriteBatteryAlert.evaluate(batteryLevel: 20, alertLevel: 20, isAlerted: false)
		#expect(first == .init(notifies: true, isAlerted: true))
		let next = FavoriteBatteryAlert.evaluate(batteryLevel: 18, alertLevel: 20, isAlerted: first.isAlerted)
		#expect(next == .init(notifies: false, isAlerted: true))
	}

	@Test func rearmsOnlyAfterClimbingPastTheMargin() {
		#expect(FavoriteBatteryAlert.evaluate(batteryLevel: 29, alertLevel: 20, isAlerted: true).isAlerted)
		#expect(!FavoriteBatteryAlert.evaluate(batteryLevel: 30, alertLevel: 20, isAlerted: true).isAlerted)
		// 101 is how a node on external power reports.
		#expect(!FavoriteBatteryAlert.evaluate(batteryLevel: 101, alertLevel: 20, isAlerted: true).isAlerted)
	}

	@Test func unknownLevelAndOffDoNothing() {
		#expect(FavoriteBatteryAlert.evaluate(batteryLevel: 0, alertLevel: 20, isAlerted: false) == .init(notifies: false, isAlerted: false))
		#expect(FavoriteBatteryAlert.evaluate(batteryLevel: 0, alertLevel: 20, isAlerted: true) == .init(notifies: false, isAlerted: true))
		#expect(FavoriteBatteryAlert.evaluate(batteryLevel: 5, alertLevel: 0, isAlerted: false) == .init(notifies: false, isAlerted: false))
	}
}

@Suite("Favorite battery alerts from telemetry", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct FavoriteBatteryAlertIngestTests {

	private static let connectedNode: Int64 = 0x0BA7_FFFF

	private func batteryPacket(from nodeNum: Int64, level: UInt32) throws -> MeshPacket {
		var metrics = DeviceMetrics()
		metrics.batteryLevel = level
		var telemetry = Telemetry()
		telemetry.deviceMetrics = metrics
		telemetry.time = 1_700_000_000

		var data = DataMessage()
		data.payload = try telemetry.serializedData()
		data.portnum = .telemetryApp

		var packet = MeshPacket()
		packet.id = UInt32.random(in: 1...UInt32.max)
		packet.from = UInt32(nodeNum)
		packet.to = UInt32.max
		packet.rxTime = 1_700_000_000
		packet.decoded = data
		return packet
	}

	/// Sends battery readings from one node and returns the alerts they raised.
	private func alerts(nodeNum: Int64, favorite: Bool, muted: Bool = false, settingOn: Bool = true, levels: [UInt32]) async throws -> [MeshNotification] {
		let store = UserDefaults.standard
		let keys: [UserDefaults.Keys] = [.lowBatteryNotifications, .favoriteLowBatteryLevel, .favoriteBatteryAlertedNodes]
		let previous = keys.map { store.object(forKey: $0.rawValue) }
		defer {
			for (key, value) in zip(keys, previous) { store.set(value, forKey: key.rawValue) }
		}
		UserDefaults.lowBatteryNotifications = settingOn
		UserDefaults.favoriteLowBatteryLevel = 20
		UserDefaults.favoriteBatteryAlertedNodes = []

		let context = ModelContext(sharedModelContainer)
		let user = UserEntity()
		context.insert(user)
		user.num = nodeNum
		user.longName = "Roof Node"
		user.mute = muted
		let node = NodeInfoEntity()
		context.insert(node)
		node.num = nodeNum
		node.favorite = favorite
		node.user = user
		try context.save()

		let recorder = NotificationRecorder()
		let mesh = MeshPackets(modelContainer: sharedModelContainer)
		await mesh.replaceNotificationScheduler { @MainActor @Sendable in recorder.record($0) }
		for level in levels {
			await mesh.telemetryPacket(packet: try batteryPacket(from: nodeNum, level: level), connectedNode: Self.connectedNode)
		}
		// Runs after any delivery the packets queued on the main actor.
		await Task { @MainActor in }.value
		return recorder.notifications
	}

	@Test func favoriteAlertsOncePerDischarge() async throws {
		let sent = try await alerts(nodeNum: 0x0BA7_0001, favorite: true, levels: [50, 19, 18, 80, 15])
		#expect(sent.count == 2)
		#expect(sent.first?.content.contains("19") == true)
		#expect(sent.first?.content.contains("Roof Node") == true)
	}

	@Test func otherNodesDoNotAlert() async throws {
		#expect(try await alerts(nodeNum: 0x0BA7_0002, favorite: false, levels: [5]).isEmpty)
	}

	@Test func mutedFavoriteDoesNotAlert() async throws {
		#expect(try await alerts(nodeNum: 0x0BA7_0003, favorite: true, muted: true, levels: [5]).isEmpty)
	}

	@Test func lowBatterySettingOffSilencesFavorites() async throws {
		#expect(try await alerts(nodeNum: 0x0BA7_0004, favorite: true, settingOn: false, levels: [5]).isEmpty)
	}
}
