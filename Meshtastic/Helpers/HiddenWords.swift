//
//  HiddenWords.swift
//  Meshtastic
//

import Foundation

/// Channel messages containing one of these words are collapsed and don't notify. The words and
/// the channels that opt out are stored on this device, one per line.
///
/// Only messages from other people on channels are hidden. Direct messages, your own messages
/// and messages that mention you always show.
enum HiddenWords {
	static let wordsKey = UserDefaults.Keys.hiddenWords.rawValue
	static let excludedChannelsKey = UserDefaults.Keys.hiddenWordsExcludedChannels.rawValue

	/// The non-blank lines of a stored list, trimmed, without case-insensitive repeats.
	static func entries(_ stored: String) -> [String] {
		var seen = Set<String>()
		return stored.components(separatedBy: .newlines)
			.map { $0.trimmingCharacters(in: .whitespaces) }
			.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
	}

	static func stored(_ entries: [String]) -> String {
		entries.joined(separator: "\n")
	}

	/// Whether `text` contains any of `words` as a whole word or phrase, ignoring case and
	/// accents. "test" matches "Test!" but not "latest".
	static func matches(_ text: String, words: [String]) -> Bool {
		words.contains { containsWord($0, in: text) }
	}

	private static func containsWord(_ word: String, in text: String) -> Bool {
		guard let first = word.first, let last = word.last else { return false }
		var searchRange = text.startIndex..<text.endIndex
		while let found = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange) {
			// Only a letter or digit can run on into a neighbor, so "🎉" matches anywhere.
			let startsClean = !isWordCharacter(first) || found.lowerBound == text.startIndex
				|| !isWordCharacter(text[text.index(before: found.lowerBound)])
			let endsClean = !isWordCharacter(last) || found.upperBound == text.endIndex
				|| !isWordCharacter(text[found.upperBound])
			if startsClean && endsClean { return true }
			guard found.lowerBound < text.endIndex else { return false }
			searchRange = text.index(after: found.lowerBound)..<text.endIndex
		}
		return false
	}

	private static func isWordCharacter(_ character: Character) -> Bool {
		character.isLetter || character.isNumber
	}

	/// How a channel is remembered when it opts out. By name rather than slot, so the choice
	/// follows a channel that moves to another slot.
	static func channelKey(name: String?, index: Int32) -> String {
		guard let name, !name.isEmpty else { return "#\(index)" }
		return name
	}

	/// Whether a channel message from someone else should be hidden.
	///
	/// - Parameters:
	///   - storedWords: The stored word list.
	///   - storedExcludedChannels: The stored list of channels that show everything.
	///   - localNodeNum: The connected radio, whose mentions always show.
	static func hides(
		_ text: String?,
		channelKey: String,
		localNodeNum: Int64,
		storedWords: String,
		storedExcludedChannels: String
	) -> Bool {
		guard let text, !storedWords.isEmpty else { return false }
		let words = entries(storedWords)
		guard !words.isEmpty, matches(text, words: words) else { return false }
		return !entries(storedExcludedChannels).contains(channelKey)
			&& !MentionParser.containsMention(of: localNodeNum, in: text)
	}
}
