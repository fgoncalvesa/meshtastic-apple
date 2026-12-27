import SwiftUI

/// How much room is left in a message, shown only once it is nearly full.
struct TextMessageSize: View {
	let maxbytes: Int
	let totalBytes: Int
	var compact: Bool = false

	/// The remaining bytes to show, or nil while there is plenty of room.
	static func remainingToShow(totalBytes: Int, maxbytes: Int) -> Int? {
		let remaining = max(0, maxbytes - totalBytes)
		return remaining <= 40 ? remaining : nil
	}

	var body: some View {
		if let remaining = Self.remainingToShow(totalBytes: totalBytes, maxbytes: maxbytes) {
			Text("\(remaining) bytes left")
				.font(compact ? .caption : .subheadline)
				.monospacedDigit()
				.foregroundStyle(remaining == 0 ? Color.errorText : Color.onSurfaceVariant)
				.lineLimit(1)
				.fixedSize()
				.accessibilityLabel(NSLocalizedString("Message Size", comment: "VoiceOver label for message size"))
				.accessibilityValue(String(format: NSLocalizedString("Bytes Used", comment: "VoiceOver value for bytes used"), totalBytes, maxbytes))
		}
	}
}

#Preview {
	TextMessageSize(maxbytes: 200, totalBytes: 180)
}
