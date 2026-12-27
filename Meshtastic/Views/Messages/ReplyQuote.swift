import SwiftUI

/// The message being replied to, shown above the reply. Tapping it jumps to the original.
struct ReplyQuote: View {
	/// Nil when the original isn't on this phone, so there is nothing to quote or jump to.
	let text: String?
	let onTap: () -> Void

	/// The text to quote, or nil when the original is missing, deleted or empty. A deleted message
	/// must not be read.
	static func text(of message: MessageEntity?) -> String? {
		guard let message, message.modelContext != nil, !message.isDeleted,
			  message.messagePayload?.isEmpty == false else { return nil }
		return message.displayedPayload
	}

	private var displayedText: String {
		text ?? String(localized: "Original message unavailable", comment: "Shown above a reply when the message it answers isn't on this phone")
	}

	var body: some View {
		Button(action: onTap) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Image(systemName: "arrowshape.turn.up.left.fill")
					.imageScale(.small)
				Text(displayedText)
					.italic(text == nil)
					.lineLimit(2)
					.multilineTextAlignment(.leading)
			}
			.messagePill()
		}
		.buttonStyle(.plain)
		.accessibilityLabel(String(localized: "Replying to: \(displayedText)", comment: "VoiceOver: button that jumps to the quoted message being replied to. %@ is the quoted text"))
	}
}

extension View {
	/// The quiet outlined pill for lines that sit with the bubbles but aren't messages themselves.
	func messagePill() -> some View {
		font(.footnote)
			.foregroundStyle(Color.onSurfaceVariant)
			.padding(.horizontal, 12)
			.padding(.vertical, 8)
			.overlay(RoundedRectangle(cornerRadius: 15).stroke(Color(.separator)))
			.frame(minHeight: 44)
			.contentShape(Rectangle())
	}
}
