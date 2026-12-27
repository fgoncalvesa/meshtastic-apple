//
//  QuickMessages.swift
//  Meshtastic
//

import Foundation

/// A saved message the composer offers as a button.
struct QuickMessage: Codable, Equatable, Identifiable {
	var id = UUID()
	var text: String
	/// Sends on tap. Off, the text goes into the message box so it can be edited first.
	var sendsImmediately = false
}

/// Reads and writes the saved quick messages, stored on this device as JSON.
enum QuickMessages {
	static let storageKey = UserDefaults.Keys.quickMessages.rawValue

	/// Offered until the list is first edited. Fixed ids, so the buttons keep their identity
	/// between reads.
	static let defaults: [QuickMessage] = [
		QuickMessage(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, text: String(localized: "OK", comment: "Default quick message")),
		QuickMessage(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, text: String(localized: "On my way", comment: "Default quick message")),
		QuickMessage(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, text: String(localized: "I have arrived", comment: "Default quick message"))
	]

	/// Empty data means the list was never edited. A list the user emptied is stored as `[]`.
	static func decode(_ data: Data) -> [QuickMessage] {
		guard !data.isEmpty else { return defaults }
		return (try? JSONDecoder().decode([QuickMessage].self, from: data)) ?? defaults
	}

	static func encode(_ messages: [QuickMessage]) -> Data {
		(try? JSONEncoder().encode(messages)) ?? Data()
	}

	/// Trims the text and cuts it to what fits in one packet, without splitting a character.
	static func sanitized(_ text: String, maxBytes: Int) -> String {
		var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
		while result.utf8.count > maxBytes {
			result.removeLast()
		}
		return result
	}

	/// The text shown on the button, shortened so one long message can't fill the row.
	static func buttonTitle(_ text: String) -> String {
		text.count > 24 ? text.prefix(23) + "…" : text
	}

	/// The message box contents after a quick message is added to what is already typed.
	static func appending(_ text: String, to draft: String) -> String {
		guard let last = draft.last else { return text }
		return last.isWhitespace ? draft + text : draft + " " + text
	}
}
