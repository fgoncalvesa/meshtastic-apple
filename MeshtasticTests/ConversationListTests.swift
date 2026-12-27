//
//  ConversationListTests.swift
//  MeshtasticTests
//

import Foundation
import Testing

@testable import Meshtastic

@Suite("Conversation lists")
struct ConversationListTests {

	private let calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		return calendar
	}()

	private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
		calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
	}

	private func style(_ date: Date, now: Date) -> ConversationTimeText.Style {
		ConversationTimeText.style(for: date, now: now, calendar: calendar)
	}

	@Test func todayShowsTheTime() {
		#expect(style(date(2026, 12, 27, 0), now: date(2026, 12, 27, 23)) == .time)
	}

	@Test func theSameDayLastMonthShowsTheDate() {
		#expect(style(date(2026, 11, 27), now: date(2026, 12, 27)) == .date)
	}

	@Test func yesterdayIsFoundAcrossAMonthAndAYear() {
		#expect(style(date(2026, 11, 30), now: date(2026, 12, 1)) == .yesterday)
		#expect(style(date(2026, 12, 31), now: date(2027, 1, 1)) == .yesterday)
	}

	@Test func anythingOlderShowsTheDate() {
		#expect(style(date(2026, 12, 25), now: date(2026, 12, 27)) == .date)
		#expect(style(date(2026, 12, 2), now: date(2026, 12, 27)) == .date)
		#expect(style(date(2025, 12, 26), now: date(2026, 12, 27)) == .date)
	}

	@Test func aChannelWithoutANameStillHasATitle() {
		let channel = ChannelEntity()
		channel.name = ""
		channel.index = 0
		channel.role = 1
		#expect(channel.conversationTitle == String(localized: "Primary Channel"))

		channel.index = 2
		channel.role = 2
		#expect(channel.conversationTitle == String(localized: "Channel \(channel.index)"))

		channel.name = "Hiking"
		#expect(channel.conversationTitle == "Hiking")
	}

	@Test func smartQuotesAreSentStraight() {
		#expect("“It’s ‘on’”".replacingSmartQuotes == "\"It's 'on'\"")
		#expect("plain 'text'".replacingSmartQuotes == "plain 'text'")
	}
}
