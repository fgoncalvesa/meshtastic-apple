//
//  ConversationTimeText.swift
//  Meshtastic
//

import SwiftUI

/// When a conversation last had a message: the time for today, "Yesterday", or the date.
struct ConversationTimeText: View {

	enum Style: Equatable {
		case time
		case yesterday
		case date
	}

	let date: Date

	/// Compares whole calendar days. Comparing the day of the month alone matches the same day in
	/// every other month, and loses yesterday on the first of the month.
	static func style(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> Style {
		if calendar.isDate(date, inSameDayAs: now) { return .time }
		if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
		   calendar.isDate(date, inSameDayAs: yesterday) {
			return .yesterday
		}
		return .date
	}

	var body: some View {
		Group {
			switch Self.style(for: date) {
			case .time:
				Text(date, style: .time)
			case .yesterday:
				Text("Yesterday")
			case .date:
				Text(date, format: .dateTime.year(.twoDigits).month(.twoDigits).day(.twoDigits))
			}
		}
		.font(.footnote)
		.foregroundColor(.onSurfaceVariant)
	}
}
