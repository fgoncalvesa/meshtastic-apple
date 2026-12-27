import SwiftUI

/// A row of saved messages above the composer, with a button to edit them.
struct QuickMessageBar: View {
	let messages: [QuickMessage]
	let onSelect: (QuickMessage) -> Void
	let onEdit: () -> Void

	var body: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			HStack(spacing: 8) {
				ForEach(messages) { message in
					Button {
						onSelect(message)
					} label: {
						HStack(spacing: 4) {
							Text(QuickMessages.buttonTitle(message.text))
								.lineLimit(1)
							if message.sendsImmediately {
								Image(systemName: "paperplane.fill")
									.imageScale(.small)
							}
						}
						.font(.subheadline)
						.padding(.horizontal, 12)
						.frame(minHeight: 32)
						.background(Color(.secondarySystemBackground), in: Capsule())
						.frame(minHeight: 44)
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityLabel(message.text)
					.accessibilityHint(message.sendsImmediately
						? String(localized: "Sends this message now", comment: "VoiceOver hint: quick message that sends on tap")
						: String(localized: "Adds this text to your message", comment: "VoiceOver hint: quick message that fills in the message box"))
				}
				Button(action: onEdit) {
					Image(systemName: "square.and.pencil")
						.frame(minWidth: 44, minHeight: 44)
						.contentShape(Rectangle())
				}
				.accessibilityLabel(String(localized: "Edit quick messages", comment: "VoiceOver: opens the quick message editor"))
			}
			.padding(.horizontal, 15)
		}
	}
}

/// Adds, edits, reorders and deletes the saved quick messages.
struct QuickMessagesEditor: View {
	@AppStorage(QuickMessages.storageKey) private var storedMessages = Data()
	@State private var newText = ""
	let maxBytes: Int

	private var messages: [QuickMessage] { QuickMessages.decode(storedMessages) }

	private var newMessageText: String {
		QuickMessages.sanitized(newText, maxBytes: maxBytes)
	}

	var body: some View {
		SheetNavigationStack {
			Form {
				Section {
					TextField("New quick message", text: $newText)
						.onSubmit(add)
					Button("Add", systemImage: "plus", action: add)
						.disabled(newMessageText.isEmpty)
				}
				Section {
					ForEach(messages) { message in
						VStack(alignment: .leading) {
							TextField("Message", text: textBinding(for: message), axis: .vertical)
							Toggle("Send right away", isOn: sendsImmediatelyBinding(for: message))
								.font(.subheadline)
								.foregroundStyle(.secondary)
						}
					}
					.onDelete { offsets in
						update { $0.remove(atOffsets: offsets) }
					}
					.onMove { source, destination in
						update { $0.move(fromOffsets: source, toOffset: destination) }
					}
				} footer: {
					Text("Tapping a quick message adds it to the message box, or sends it at once when Send right away is on. Quick messages stay on this device.")
				}
			}
			.navigationTitle("Quick Messages")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .topBarTrailing) {
					EditButton()
				}
			}
			.sheetCloseButton()
		}
		.onDisappear(perform: cleanUp)
	}

	private func add() {
		let text = newMessageText
		guard !text.isEmpty else { return }
		update { $0.append(QuickMessage(text: text)) }
		newText = ""
	}

	private func update(_ change: (inout [QuickMessage]) -> Void) {
		var edited = messages
		change(&edited)
		storedMessages = QuickMessages.encode(edited)
	}

	/// Drops rows whose text was cleared, and trims and shortens the rest.
	private func cleanUp() {
		let cleaned = messages.compactMap { message -> QuickMessage? in
			var message = message
			message.text = QuickMessages.sanitized(message.text, maxBytes: maxBytes)
			return message.text.isEmpty ? nil : message
		}
		if cleaned != messages {
			storedMessages = QuickMessages.encode(cleaned)
		}
	}

	private func textBinding(for message: QuickMessage) -> Binding<String> {
		Binding(
			get: { messages.first { $0.id == message.id }?.text ?? "" },
			set: { text in
				update { list in
					guard let index = list.firstIndex(where: { $0.id == message.id }) else { return }
					list[index].text = text
				}
			}
		)
	}

	private func sendsImmediatelyBinding(for message: QuickMessage) -> Binding<Bool> {
		Binding(
			get: { messages.first { $0.id == message.id }?.sendsImmediately ?? false },
			set: { sendsImmediately in
				update { list in
					guard let index = list.firstIndex(where: { $0.id == message.id }) else { return }
					list[index].sendsImmediately = sendsImmediately
				}
			}
		)
	}
}

#Preview {
	QuickMessageBar(messages: QuickMessages.defaults, onSelect: { _ in }, onEdit: {})
}
