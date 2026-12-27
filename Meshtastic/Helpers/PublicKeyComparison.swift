//
//  PublicKeyComparison.swift
//  Meshtastic
//

import CryptoKit
import Foundation

/// One of a contact's two public keys, checked and ready to show.
struct PublicKeySummary: Equatable {
	enum State: Equatable {
		case notStored
		case invalidLength
		case valid
	}

	/// Curve25519 public keys are always this long.
	static let validLength = 32

	let state: State
	/// Nil when there is no key.
	let byteCount: Int?
	/// The first 16 hex characters of the key's SHA-256, in groups of 4. Only for a valid key.
	let fingerprint: String?
	/// The full public key. Only for a valid key.
	let base64: String?
	/// Nil when there is no key, or when it isn't known.
	let receivedAt: Date?

	init(key: Data?, receivedAt: Date?) {
		guard let key, !key.isEmpty else {
			state = .notStored
			byteCount = nil
			fingerprint = nil
			base64 = nil
			self.receivedAt = nil
			return
		}
		byteCount = key.count
		self.receivedAt = receivedAt
		guard key.count == Self.validLength else {
			state = .invalidLength
			fingerprint = nil
			base64 = nil
			return
		}
		state = .valid
		fingerprint = Self.fingerprint(of: key)
		base64 = key.base64EncodedString()
	}

	private static func fingerprint(of key: Data) -> String {
		let bytes = Array(SHA256.hash(data: key).prefix(8))
		return stride(from: 0, to: bytes.count, by: 2)
			.map { String(format: "%02x%02x", bytes[$0], bytes[$0 + 1]) }
			.joined(separator: " ")
	}
}

/// The key saved for a contact next to the different one that arrived later.
struct PublicKeyComparison: Equatable {
	let saved: PublicKeySummary
	let new: PublicKeySummary

	init(savedKey: Data?, savedAt: Date?, newKey: Data?, newAt: Date?) {
		saved = PublicKeySummary(key: savedKey, receivedAt: savedAt)
		new = PublicKeySummary(key: newKey, receivedAt: newAt)
	}

	init(user: UserEntity) {
		self.init(
			savedKey: user.publicKey,
			savedAt: user.publicKeyReceivedAt,
			newKey: user.newPublicKey,
			newAt: user.newPublicKeyReceivedAt
		)
	}

	/// Both keys are valid and the same, so there is nothing to warn about.
	var keysMatch: Bool {
		saved.state == .valid && new.state == .valid && saved.base64 == new.base64
	}
}

/// When a node last restarted, worked out from the uptime it reported.
struct NodeRestartEstimate: Equatable {
	/// Nil when the node hasn't reported it.
	let uptimeSeconds: Int?
	/// When the node reported its uptime.
	let reportedAt: Date?
	let lastRestart: Date?

	init(uptimeSeconds: Int32?, reportedAt: Date?, now: Date = Date()) {
		guard let uptimeSeconds, uptimeSeconds >= 0 else {
			self.uptimeSeconds = nil
			self.reportedAt = nil
			lastRestart = nil
			return
		}
		self.uptimeSeconds = Int(uptimeSeconds)
		// A report from the future means the node's clock is wrong, so its time says nothing.
		guard let reportedAt, reportedAt.timeIntervalSince1970 > 0, reportedAt <= now.addingTimeInterval(300) else {
			self.reportedAt = nil
			lastRestart = nil
			return
		}
		self.reportedAt = reportedAt
		lastRestart = reportedAt.addingTimeInterval(-TimeInterval(uptimeSeconds))
	}
}
