//
//  ConversationRow.swift
//  Meshtastic
//

import SwiftUI

/// The row both Messages lists use: who, when, and the latest message, with the unread count
/// beside the preview.
struct ConversationRow<Avatar: View, Accessories: View>: View {
	@Environment(\.dynamicTypeSize) private var dynamicTypeSize

	let title: String
	var subtitle: LocalizedStringKey?
	var date: Date?
	var preview: String?
	/// Whether the preview stands in for a message rather than quoting it.
	var isPreviewPlaceholder = false
	var unreadCount: Int = 0
	var unreadLabel: String = ""
	@ViewBuilder let avatar: Avatar
	/// Small state glyphs after the name, such as the lock.
	@ViewBuilder let accessories: Accessories

	private var isUnread: Bool { unreadCount > 0 }

	var body: some View {
		HStack(spacing: 12) {
			avatar
			VStack(alignment: .leading, spacing: 3) {
				if dynamicTypeSize.isAccessibilitySize {
					titleLine
					timeText
				} else {
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						titleLine
						Spacer(minLength: 0)
						timeText
					}
				}
				if let subtitle {
					Text(subtitle)
						.font(.caption)
						.foregroundStyle(Color.onSurfaceVariant)
				}
				if preview != nil || isUnread {
					HStack(alignment: .top, spacing: 8) {
						MessagePreviewText(preview ?? " ")
							.font(.subheadline)
							.italic(isPreviewPlaceholder)
							.foregroundStyle(isUnread && !isPreviewPlaceholder ? Color.primary : Color.onSurfaceVariant)
							.lineLimit(2)
						Spacer(minLength: 0)
						if isUnread {
							unreadBadge
						}
					}
				}
			}
		}
		.padding(.vertical, 4)
	}

	private var titleLine: some View {
		HStack(alignment: .firstTextBaseline, spacing: 6) {
			Text(title)
				.font(.headline)
				.lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
			accessories
				.font(.caption)
		}
	}

	@ViewBuilder private var timeText: some View {
		if let date {
			ConversationTimeText(date: date)
				.lineLimit(1)
				.layoutPriority(1)
		}
	}

	private var unreadBadge: some View {
		Text(unreadCount, format: .number)
			.font(.caption.weight(.semibold))
			.monospacedDigit()
			.foregroundStyle(Color.onAmber)
			.padding(.horizontal, 7)
			.padding(.vertical, 2)
			.background(Color.amber, in: Capsule())
			.accessibilityLabel(unreadLabel)
	}
}
