//
//  MessageEntity.swift
//  Meshtastic
//
//  SwiftData model for messages.
//

import Foundation
import SwiftData

@Model
final class MessageEntity {
	var ackError: Int32 = 0
	var ackSNR: Float = 0.0
	var ackTimestamp: Int32 = 0
	var admin: Bool = false
	var adminDescription: String?
	var channel: Int32 = 0
	var isEmoji: Bool = false
	@Attribute(.unique) var messageId: Int64 = 0
	var messagePayload: String? = ""
	var messagePayloadMarkdown: String?
	var messagePayloadTranslated: String?
	var messagePayloadTranslatedMarkdown: String?
	var messageTimestamp: Int32 = 0
	var pkiEncrypted: Bool = false
	var portNum: Int32 = 0
	var publicKey: Data?
	var read: Bool = false
	var realACK: Bool = false
	var receivedACK: Bool = false
	var relayNode: Int64 = 0
	var relays: Int16 = 0
	var replyID: Int64 = 0
	var rssi: Int32 = 0
	var showTranslatedMessage: Bool = false
	var snr: Float = 0.0
	/// True when the radio verified this received broadcast's XEdDSA signature (MeshPacket.xeddsa_signed, field 22).
	/// Firmware only ever sets this on broadcasts — never on DMs — so it can be trusted on its own.
	var xeddsaSigned: Bool = false

	// How a sent message ended. Optional so older messages, which never stored these, read as
	// "Not reported" instead of a made-up value.
	/// When the app last sent this message, on the phone's clock.
	var sentAt: Date?
	/// When the result reached the app, on the phone's clock.
	var resultReceivedAt: Date?
	/// The node that sent the routing packet with the result.
	var resultReporter: Int64?
	/// Whether that node was the connected radio when the result arrived.
	var resultFromConnectedNode: Bool?
	/// The signal strength of the packet with the result, as the connected radio heard it. Its SNR
	/// is `ackSNR` and its relay is `relayNode`, where 0 means the radio didn't send one.
	var resultRSSI: Int32?
	/// How many hops that packet took to reach the connected radio.
	var resultHops: Int32?

	// The connected radio when the message was last sent. Written together by `SendConditions`.
	var sentFromNode: Int64?
	var sentHopLimit: Int32?
	/// False when the radio used its own LoRa settings instead of a preset.
	var sentWithPreset: Bool?
	var sentModemPreset: Int32?
	/// When the radio measured the three readings below.
	var sentMetricsTime: Date?
	var sentChannelUtilization: Float?
	var sentAirUtilTx: Float?
	var sentBatteryLevel: Int32?
	/// What the user called the test they were running, such as "Attic".
	var testLabel: String?

	var fromUser: UserEntity?
	var toUser: UserEntity?

	init() {}
}

extension MessageEntity {
	/// Drops later occurrences of a repeated `messageId`, preserving order.
	///
	/// `messageId` is `@Attribute(.unique)`, but uniqueness is enforced per save:
	/// a sent message (main context) and its mesh echo (ingest actor) can coexist
	/// briefly before the constraint merges them. The message lists key their
	/// `ForEach` on `messageId`, and handing SwiftUI duplicate ids corrupts the
	/// List's collection-view batch update, which crashes. First occurrence wins —
	/// in the lists' chronological order that is the row the user already sees.
	static func deduplicatedByMessageId(_ messages: [MessageEntity]) -> [MessageEntity] {
		var seen = Set<Int64>()
		seen.reserveCapacity(messages.count)
		return messages.filter { seen.insert($0.messageId).inserted }
	}
}
