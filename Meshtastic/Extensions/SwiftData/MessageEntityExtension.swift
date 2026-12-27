//
//  MessageEntityExtension.swift
//  Meshtastic
//
//  Created by Ben on 8/22/23.
//

@preconcurrency import SwiftData
import CoreLocation
import Foundation
import MapKit
import MeshtasticProtobufs
import SwiftUI

extension MessageEntity {
	var hasTranslatedPayload: Bool {
		!(messagePayloadTranslated?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
	}

	var displayedPayload: String {
		if showTranslatedMessage, hasTranslatedPayload {
			return messagePayloadTranslated ?? messagePayload ?? "EMPTY MESSAGE"
		}
		return messagePayload ?? "EMPTY MESSAGE"
	}

	var displayedMarkdownPayload: String {
		if showTranslatedMessage, hasTranslatedPayload {
			return messagePayloadTranslatedMarkdown ?? messagePayloadTranslated ?? messagePayload ?? "EMPTY MESSAGE"
		}
		return messagePayloadMarkdown ?? messagePayload ?? "EMPTY MESSAGE"
	}

	var timestamp: Date {
		let time = messageTimestamp
		return Date(timeIntervalSince1970: TimeInterval(time))
	}

	var canRetry: Bool {
		let re = RoutingError(rawValue: Int(ackError))
		return re?.canRetry ?? false
	}

	/// Grace period after which an unacknowledged outgoing message is treated as failed
	/// (retryable) rather than an endless "Sending…". The radio ack/naks a `wantAck` message
	/// within its retransmit window (well under a minute); well past that with no response, the
	/// ack/nak never reached the app — typically we were disconnected when it arrived — and the
	/// message is orphaned. Kept generous so a slow, multi-hop mesh doesn't trip a false timeout.
	static let sendAckTimeout: TimeInterval = 5 * 60

	/// Puts a failed message back into the sending state so it can go out again under its own id.
	///
	/// The timestamp has to move with the ack fields. `deliveryStatus` decides between "Sending…"
	/// and "Not delivered" by how long ago the message was sent, so a resend that kept the
	/// original timestamp would be past `sendAckTimeout` already and the row would show as failed
	/// again straight away.
	func markResending(at date: Date = Date()) {
		sentAt = date
		receivedACK = false
		realACK = false
		ackError = 0
		messageTimestamp = Int32(date.timeIntervalSince1970)
	}

	/// Marks a new message as failed when its first transmit never reached the radio, so the row
	/// offers a retry right away instead of showing "Sending…" until `sendAckTimeout`.
	///
	/// An acknowledgement or a routing error that arrived first is kept.
	func markSendFailed() {
		guard !receivedACK, ackError == 0 else { return }
		ackError = Int32(RoutingError.noInterface.rawValue)
	}

	/// Puts a message back the way it was when a resend never made it onto the air.
	///
	/// Without this the row keeps the fresh timestamp `markResending` gave it and shows
	/// "Sending…" with no retry action, until the ack timeout turns it into "Not delivered"
	/// minutes later. Restoring the old error and timestamp brings the retry action straight
	/// back and leaves the message where it was in the conversation.
	///
	/// An acknowledgement that arrived while the transmit was failing wins: the message did get
	/// through, whatever the transport reported afterwards.
	func markResendFailed(ackError previousAckError: Int32, timestamp previousTimestamp: Int32, sentAt previousSentAt: Date? = nil) {
		guard !receivedACK, ackError == 0 else { return }
		sentAt = previousSentAt
		ackError = previousAckError
		messageTimestamp = previousTimestamp
	}

	/// Stores the result a routing packet reports for this message.
	///
	/// A direct message can get several: the connected radio's own packet when it hears the message
	/// repeated, then the recipient's answer. The recipient's answer is kept over anything the
	/// connected radio says later, and a confirmation is kept over the radio later giving up.
	func recordResult(_ error: Routing.Error, from packet: MeshPacket, connectedNodeNum: Int64, at date: Date = Date()) {
		let isFromConnectedNode = Int64(packet.from) == connectedNodeNum
		let isConfirmation = error == .none
		let isSuperseded = isFromConnectedNode && (realACK || (receivedACK && !isConfirmation))
		if isConfirmation {
			receivedACK = true
			relays += 1
			// The recipient's own answer to a direct message. An error from it is an answer too,
			// but it doesn't mean the message was delivered.
			if toUser != nil, packet.to != packet.from { realACK = true }
		}
		guard !isSuperseded else { return }

		ackError = Int32(error.rawValue)
		relayNode = Int64(packet.relayNode)
		ackSNR = packet.rxSnr
		ackTimestamp = packet.rxTime > 0
			? Int32(truncatingIfNeeded: packet.rxTime)
			: Int32(date.timeIntervalSince1970)
		resultReceivedAt = date
		resultReporter = packet.from == 0 ? nil : Int64(packet.from)
		resultFromConnectedNode = packet.from == 0 ? nil : isFromConnectedNode
	}

	/// Whether a result came back for the latest attempt. The result fields below it are only
	/// overwritten by the next result, so they are stale while a resend is still waiting.
	var hasResult: Bool { receivedACK || ackError != 0 }

	/// Seconds from handing the message to the radio until its result reached the app, both on the
	/// phone's clock.
	var timeToResult: TimeInterval? {
		guard let sentAt, let resultReceivedAt, resultReceivedAt >= sentAt else { return nil }
		return resultReceivedAt.timeIntervalSince(sentAt)
	}

	/// Whether the recipient of a direct message reported an error. A relay may have confirmed the
	/// message before that.
	private var wasRejectedByRecipient: Bool {
		!realACK && ackError != 0 && resultFromConnectedNode == false
	}

	func deliveryStatus(isDirectMessage: Bool) -> MessageDeliveryStatus {
		if receivedACK, !(isDirectMessage && wasRejectedByRecipient) {
			if isDirectMessage {
				return realACK ? .deliveredToRecipient : .relayedNotConfirmed
			}
			return .deliveredToMesh
		}

		guard ackError != 0 else {
			// No ACK and no routing error yet. The radio ack/naks a wantAck message within its
			// retransmit window; once the grace period passes with no response, the ack/nak never
			// reached us (usually we were disconnected when it arrived) and the message is orphaned
			// — surface it as retryable rather than an endless "Sending…". Purely derived from the
			// send time, so the row flips the next time it renders (e.g. on opening the conversation).
			if messageTimestamp > 0,
			   Date().timeIntervalSince1970 - Double(messageTimestamp) > Self.sendAckTimeout {
				return .notDelivered
			}
			return .sending
		}

		if let routingError = RoutingError(rawValue: Int(ackError)) {
			return .failed(routingError)
		}

		return MessageDeliveryStatus(
			text: "Could not send message".localized,
			detail: "The radio reported an unknown delivery error.".localized,
			systemImage: "exclamationmark.circle.fill",
			color: .warningText,
			canRetry: true
		)
	}

	@MainActor
	var tapbacks: [MessageEntity] {
		let context = PersistenceController.shared.context
		let msgId = self.messageId
		let descriptor = FetchDescriptor<MessageEntity>(
			predicate: #Predicate<MessageEntity> { msg in
				msg.replyID == msgId && msg.isEmoji == true
			},
			sortBy: [SortDescriptor(\MessageEntity.messageTimestamp, order: .forward)]
		)
		return (try? context.fetch(descriptor)) ?? []
	}

	/// Whether a time goes above this message: on the first one, after a quiet quarter of an hour,
	/// and on a new day.
	func displayTimestamp(aboveMessage: MessageEntity?, calendar: Calendar = .current) -> Bool {
		guard let aboveMessage else { return true }
		return timestamp.timeIntervalSince(aboveMessage.timestamp) > 15 * 60
			|| !calendar.isDate(timestamp, inSameDayAs: aboveMessage.timestamp)
	}

	@MainActor
	func relayDisplay() -> String? {
		// This message can be read from a retained row after it (or the models it reaches through)
		// were deleted underneath the list; reading a persisted property of a dead @Model fatally
		// traps in SwiftData (SIGTRAP). Bail while `self` is no longer live before touching any of
		// its stored properties. Mirrors the row guard in ChannelMessageRow/UserMessageRow (#2014).
		guard modelContext != nil, !isDeleted else { return nil }

		guard self.relayNode != 0 else { return nil }
		let relaySuffix = Int64(self.relayNode & 0xFF)
		let hexFallback = String(format: "Node 0x%02X", UInt32(self.relayNode & 0xFF))

		let context = PersistenceController.shared.context
		let descriptor = FetchDescriptor<UserEntity>()

		guard let users = try? context.fetch(descriptor) else {
			return hexFallback
		}
		// Only consider users still live in the context — a freshly-fetched set can still contain
		// entries being torn down, and reading their name or `userNode` relationship would trap.
		let matchingUsers = users.filter { user in
			user.modelContext != nil && !user.isDeleted && (user.num & 0xFF) == relaySuffix
		}

		// If exactly one match is found, return its name
		if matchingUsers.count == 1 {
			let name = matchingUsers.first!.displayLongName
			if !name.isEmpty { return name }
		}

		// If no exact match, find the node with the smallest hopsAway. Users whose hops are unknown
		// can't be ranked, so filter them out before comparing — leaving them in makes the comparator
		// return false for every pair involving them, which isn't a strict weak ordering and lets a
		// nil-hops user "win" purely by its position in the array. Fall back to the first match when
		// none have hops. `liveUserNode` guards the relationship read so a faulted node can't trap.
		let rankable = matchingUsers.filter { $0.liveUserNode?.hopsAway != nil }
		if let closestNode = rankable.min(by: { ($0.liveUserNode?.hopsAway ?? .max) < ($1.liveUserNode?.hopsAway ?? .max) })
			?? matchingUsers.first {
			let name = closestNode.displayLongName
			if !name.isEmpty { return name }
		}

		// Fallback to hex node number if no matches
		return hexFallback
	}

	/// Whether this message is a PKI-encrypted direct message. The same test MessageText's
	/// `cornerBadges` uses for the lock badge.
	func isEncryptedMessage(isCurrentUser: Bool) -> Bool {
		(pkiEncrypted && realACK) || (!isCurrentUser && pkiEncrypted)
	}

	/// Whether this is a store-and-forward broadcast. The same test MessageText's `cornerBadges`
	/// uses for the envelope badge.
	var isStoreForwardMessage: Bool {
		portNum == Int32(PortNum.storeForwardApp.rawValue)
	}

	/// Whether this message shows the detection-sensor overlay for the given destination. The same
	/// test MessageText's `messageOverlays` uses for the sensor badge.
	func isDetectionSensorMessage(destination: MessageDestination) -> Bool {
		destination.showsDetectionSensorBadge && portNum == Int32(PortNum.detectionSensorApp.rawValue)
	}

	/// Whether the translated body is currently displayed in place of the original. The same test
	/// MessageText's `messageOverlays` uses for the translate badge.
	var isShowingTranslatedText: Bool {
		showTranslatedMessage && hasTranslatedPayload
	}

	/// A status badge shown on a message bubble: an encryption lock, a signing shield, a
	/// store-and-forward envelope, a detection-sensor icon, or a translation indicator. Each case
	/// owns its own localized VoiceOver label so MessageText's individual badge overlays and the
	/// message rows' combined `accessibilityLabel` always read the same text for the same badge.
	enum StatusBadge {
		case encrypted
		case verified
		case storeForward
		case detectionSensor
		case translated

		var label: String {
			switch self {
			case .encrypted:
				return String(localized: "Encrypted message", comment: "VoiceOver label for the PKI-encrypted direct message badge")
			case .verified:
				return String(localized: "Verified sender", comment: "VoiceOver label for the signed and verified broadcast badge")
			case .storeForward:
				return String(localized: "Store and forward message", comment: "VoiceOver label for the store-and-forward badge")
			case .detectionSensor:
				return String(localized: "Detection sensor", comment: "VoiceOver label for the detection sensor message badge")
			case .translated:
				return String(localized: "Showing translated text", comment: "VoiceOver label for the translated message badge")
			}
		}
	}

	/// The status badges currently active on this message for the given destination and sender
	/// context. This is the single source of truth both MessageText's per-badge overlays and the
	/// message rows' combined `accessibilityLabel` read from, so the combined label can never
	/// silently drop a badge the overlay is showing (issue #016 T003).
	func activeStatusBadges(destination: MessageDestination, isCurrentUser: Bool) -> [StatusBadge] {
		var badges: [StatusBadge] = []
		if isEncryptedMessage(isCurrentUser: isCurrentUser) { badges.append(.encrypted) }
		if xeddsaSigned { badges.append(.verified) }
		if isStoreForwardMessage { badges.append(.storeForward) }
		if isDetectionSensorMessage(destination: destination) { badges.append(.detectionSensor) }
		if isShowingTranslatedText { badges.append(.translated) }
		return badges
	}
}

extension UserEntity {
	/// The `userNode` relationship, but only when this user is still live in its context. Reading a
	/// relationship on a deleted/zombie @Model fatally traps in SwiftData; callers on render paths
	/// use this so a node pruned underneath them can't crash the read.
	var liveUserNode: NodeInfoEntity? {
		guard modelContext != nil, !isDeleted else { return nil }
		return userNode
	}
}
