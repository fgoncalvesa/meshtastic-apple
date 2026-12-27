//
//  HiddenWordsTests.swift
//  MeshtasticTests
//

import Foundation
import MeshtasticProtobufs
import SwiftData
import Testing
@testable import Meshtastic

@Suite("Hidden words rule")
struct HiddenWordsRuleTests {

	private func hides(_ text: String?, words: String, excluded: String = "", channel: String = "LongFast") -> Bool {
		HiddenWords.hides(text, channelKey: channel, localNodeNum: 0xDEAD_BEEF, storedWords: words, storedExcludedChannels: excluded)
	}

	@Test func matchesWholeWordsIgnoringCaseAndAccents() {
		#expect(hides("Test!", words: "test"))
		#expect(hides("just a test", words: "test"))
		#expect(hides("Café open", words: "cafe"))
		#expect(!hides("the latest news", words: "test"))
		#expect(!hides("testing", words: "test"))
		// A partial match earlier in the text must not stop a later whole match.
		#expect(hides("latest test", words: "test"))
	}

	@Test func matchesPhrasesAndEmoji() {
		#expect(hides("Good morning all", words: "radio\ngood morning"))
		#expect(hides("party🎉time", words: "🎉"))
	}

	@Test func emptyListsHideNothing() {
		#expect(!hides("test", words: ""))
		#expect(!hides("test", words: " \n\n"))
		#expect(!hides(nil, words: "test"))
	}

	@Test func mentionsAndExcludedChannelsAlwaysShow() {
		#expect(!hides("test @!deadbeef", words: "test"))
		#expect(!hides("test", words: "test", excluded: "Admin\nLongFast"))
		#expect(hides("test", words: "test", excluded: "Admin"))
	}

	@Test func entriesDropBlanksAndRepeats() {
		#expect(HiddenWords.entries(" test \n\nTest\nfoo") == ["test", "foo"])
	}
}

@Suite("Hidden words and notifications", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct HiddenWordsNotificationTests {

	private let connectedNode: Int64 = 0x0000_0E01
	private let peerNode: Int64 = 0x0000_0E02

	private func seedChannel() throws {
		let context = ModelContext(sharedModelContainer)
		let sender = UserEntity()
		context.insert(sender)
		sender.num = peerNode
		sender.longName = "Peer"
		sender.shortName = "PR"

		let channel = ChannelEntity()
		context.insert(channel)
		channel.index = 0
		channel.name = "Primary"
		let myInfo = MyInfoEntity()
		context.insert(myInfo)
		myInfo.myNodeNum = connectedNode
		myInfo.channels = [channel]
		try context.save()
	}

	private func notifications(for text: String, id: UInt32) async throws -> [MeshNotification] {
		let previousWords = UserDefaults.hiddenWords
		let previousChannel = UserDefaults.channelMessageNotifications
		UserDefaults.hiddenWords = "test"
		UserDefaults.channelMessageNotifications = true
		defer {
			UserDefaults.hiddenWords = previousWords
			UserDefaults.channelMessageNotifications = previousChannel
		}
		try seedChannel()

		var data = DataMessage()
		data.portnum = .textMessageApp
		data.payload = Data(text.utf8)
		var packet = MeshPacket()
		packet.id = id
		packet.from = UInt32(peerNode)
		packet.to = Constants.maximumNodeNum
		packet.decoded = data

		let recorder = NotificationRecorder()
		let mesh = MeshPackets(modelContainer: sharedModelContainer)
		await mesh.replaceNotificationScheduler { @MainActor @Sendable in recorder.record($0) }
		await mesh.textMessageAppPacket(packet: packet, wantRangeTestPackets: true, connectedNode: connectedNode, appState: nil)
		// Runs after any delivery the packet queued on the main actor.
		await Task { @MainActor in }.value
		return recorder.notifications
	}

	@Test func hiddenMessageDoesNotNotify() async throws {
		#expect(try await notifications(for: "Test 123", id: 0x00E0_0001).isEmpty)
	}

	@Test func otherMessageStillNotifies() async throws {
		#expect(try await notifications(for: "Dinner at six", id: 0x00E0_0002).count == 1)
	}
}
