//
//  HiddenWordsEditor.swift
//  Meshtastic
//

import SwiftUI

/// Edits the list of words that hide a channel message.
struct HiddenWordsEditor: View {
	@AppStorage(HiddenWords.wordsKey) private var storedWords = ""
	@State private var newWord = ""

	private var words: [String] { HiddenWords.entries(storedWords) }

	private var trimmedNewWord: String {
		newWord.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	var body: some View {
		SheetNavigationStack {
			Form {
				Section {
					TextField("Word or phrase", text: $newWord)
						.autocorrectionDisabled()
						.textInputAutocapitalization(.never)
						.onSubmit(add)
					AddRowButton(action: add)
						.disabled(trimmedNewWord.isEmpty)
				} footer: {
					Text("Channel messages from other people that contain one of these words are collapsed and don't notify you. Tap a collapsed message to read it. Direct messages and messages that mention you always show.")
						.foregroundStyle(Color.onSurfaceVariant)
				}
				Section {
					if words.isEmpty {
						Text("No words are hidden yet.")
							.foregroundStyle(Color.onSurfaceVariant)
					} else {
						ForEach(words, id: \.self) { word in
							Text(word)
						}
						.onDelete { offsets in
							var edited = words
							edited.remove(atOffsets: offsets)
							storedWords = HiddenWords.stored(edited)
						}
					}
				}
			}
			.navigationTitle("Hidden Words")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					EditButton()
				}
			}
			.sheetCloseButton()
		}
	}

	private func add() {
		guard !trimmedNewWord.isEmpty else { return }
		storedWords = HiddenWords.stored(HiddenWords.entries(HiddenWords.stored(words + [trimmedNewWord])))
		newWord = ""
	}
}

#Preview {
	HiddenWordsEditor()
}
