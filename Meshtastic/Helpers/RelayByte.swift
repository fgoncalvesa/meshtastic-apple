import Foundation
import SwiftData

/// The relay a packet names, which is only the last byte of that node's number. Several nodes can
/// share it, so it never identifies one.
struct RelayByte: Equatable, CustomStringConvertible {
	let value: UInt8

	/// Nil for 0, which means the radio didn't name a relay.
	init?(_ relayNode: Int64) {
		let byte = UInt8(truncatingIfNeeded: relayNode)
		guard byte != 0 else { return nil }
		value = byte
	}

	var description: String { String(format: "0x%02X", value) }

	/// The firmware sends 0xFF for a node whose number ends in 00, because 0 means no relay.
	func matches(_ nodeNum: Int64) -> Bool {
		let byte = UInt8(truncatingIfNeeded: nodeNum)
		return (byte == 0 ? 0xFF : byte) == value
	}

	/// Every known node this byte could stand for, by name.
	///
	/// - Parameter ownNode: The connected radio, which can't have relayed a packet to itself.
	func possibleNodes(in context: ModelContext, except ownNode: Int64?) -> [UserEntity] {
		let users = (try? context.fetch(FetchDescriptor<UserEntity>())) ?? []
		// A fetched user can still be on its way out, and reading a deleted one traps.
		return users
			.filter { $0.modelContext != nil && !$0.isDeleted && $0.num != ownNode && matches($0.num) }
			.sorted { $0.displayLongName.localizedStandardCompare($1.displayLongName) == .orderedAscending }
	}
}
