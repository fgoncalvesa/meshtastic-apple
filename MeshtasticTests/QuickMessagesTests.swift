//
//  QuickMessagesTests.swift
//  MeshtasticTests
//

import Foundation
import Testing
@testable import Meshtastic

@Suite("Quick messages")
struct QuickMessagesTests {

	@Test func neverEditedListOffersTheDefaults() {
		#expect(QuickMessages.decode(Data()) == QuickMessages.defaults)
	}

	@Test func emptiedListStaysEmpty() {
		#expect(QuickMessages.decode(QuickMessages.encode([])).isEmpty)
	}

	@Test func editedListSurvivesARoundTrip() {
		let messages = [
			QuickMessage(text: "At camp", sendsImmediately: true),
			QuickMessage(text: "Call me 📞")
		]
		#expect(QuickMessages.decode(QuickMessages.encode(messages)) == messages)
	}

	@Test func sanitizedTrimsAndNeverSplitsACharacter() {
		#expect(QuickMessages.sanitized("  OK \n", maxBytes: 200) == "OK")
		// Each emoji is 4 bytes, so 10 bytes hold two of them.
		#expect(QuickMessages.sanitized("👍👍👍", maxBytes: 10) == "👍👍")
	}

	@Test func appendingAddsOneSpaceOnlyWhenNeeded() {
		#expect(QuickMessages.appending("OK", to: "") == "OK")
		#expect(QuickMessages.appending("OK", to: "Got it.") == "Got it. OK")
		#expect(QuickMessages.appending("OK", to: "Got it. ") == "Got it. OK")
	}
}
