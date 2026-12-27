import Foundation
import SwiftData
import Testing

@testable import Meshtastic

@Suite("Reply quote")
@MainActor
struct ReplyQuoteTests {

	private func makeContainer() throws -> ModelContainer {
		try ModelContainer(
			for: Schema(MeshtasticSchema.allModels),
			configurations: ModelConfiguration(isStoredInMemoryOnly: true)
		)
	}

	@Test func quotesTheOriginal() throws {
		let container = try makeContainer()
		let message = MessageEntity()
		message.messagePayload = "Meet at noon"
		container.mainContext.insert(message)
		#expect(ReplyQuote.text(of: message) == "Meet at noon")
	}

	@Test func missingOrEmptyOriginalHasNoText() throws {
		let container = try makeContainer()
		#expect(ReplyQuote.text(of: nil) == nil)
		let message = MessageEntity()
		container.mainContext.insert(message)
		#expect(ReplyQuote.text(of: message) == nil)
		message.messagePayload = ""
		#expect(ReplyQuote.text(of: message) == nil)
	}

	@Test func deletedOriginalHasNoText() throws {
		let container = try makeContainer()
		let message = MessageEntity()
		message.messagePayload = "Gone"
		container.mainContext.insert(message)
		try container.mainContext.save()
		container.mainContext.delete(message)
		#expect(ReplyQuote.text(of: message) == nil)
	}
}
