//
//  NodeListSortTests.swift
//  MeshtasticTests
//

import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import Meshtastic

@Suite("Node list sort")
@MainActor
struct NodeListSortTests {

	private let origin = CLLocationCoordinate2D(latitude: 40, longitude: -105)

	private func makeContext() throws -> ModelContext {
		let schema = Schema(versionedSchema: MeshtasticSchema.current)
		let config = ModelConfiguration(
			"NodeListSortTests-\(UUID().uuidString)",
			schema: schema,
			isStoredInMemoryOnly: true,
			allowsSave: true
		)
		return ModelContext(try ModelContainer(for: schema, configurations: config))
	}

	private func insertNode(_ num: Int64, name: String? = nil, hops: Int32 = 0, latitude: Double? = nil, in context: ModelContext) -> NodeInfoEntity {
		let node = NodeInfoEntity()
		context.insert(node)
		node.num = num
		node.hopsAway = hops
		if let name {
			let user = UserEntity()
			context.insert(user)
			user.num = num
			user.longName = name
			node.user = user
		}
		if let latitude {
			let position = PositionEntity()
			context.insert(position)
			position.latitudeI = Int32(latitude * 1e7)
			position.longitudeI = -1_050_000_000
			position.time = Date(timeIntervalSince1970: 1_000)
			position.latest = true
			position.nodePosition = node
		}
		return node
	}

	@Test func lastHeardKeepsTheIncomingOrder() throws {
		let context = try makeContext()
		let nodes = [3, 1, 2].map { insertNode($0, in: context) }
		#expect(NodeListSort.lastHeard.apply(to: nodes, origin: nil, context: context).map(\.num) == [3, 1, 2])
	}

	@Test func nameIgnoresCaseAndPutsUnnamedLast() throws {
		let context = try makeContext()
		let nodes = [
			insertNode(0x50F7_0001, in: context),
			insertNode(0x50F7_0002, name: "bravo", in: context),
			insertNode(0x50F7_0003, name: "Alpha", in: context),
			insertNode(0x50F7_0004, name: "Charlie", in: context)
		]
		let sorted = NodeListSort.name.apply(to: nodes, origin: nil, context: context)
		#expect(sorted.map(\.num) == [0x50F7_0003, 0x50F7_0002, 0x50F7_0004, 0x50F7_0001])
	}

	@Test func hopsPutsUnknownLastAndKeepsTies() throws {
		let context = try makeContext()
		let nodes = [
			insertNode(1, hops: -1, in: context),
			insertNode(2, hops: 3, in: context),
			insertNode(3, hops: 0, in: context),
			insertNode(4, hops: 3, in: context)
		]
		#expect(NodeListSort.hopsAway.apply(to: nodes, origin: nil, context: context).map(\.num) == [3, 2, 4, 1])
	}

	@Test func distancePutsClosestFirstAndNoPositionLast() throws {
		let context = try makeContext()
		let nodes = [
			insertNode(1, in: context),
			insertNode(2, latitude: 42, in: context),
			insertNode(3, latitude: 40.1, in: context)
		]
		try context.save()
		#expect(NodeListSort.distance.apply(to: nodes, origin: origin, context: context).map(\.num) == [3, 2, 1])
	}

	@Test func distanceWithoutAnOriginKeepsTheIncomingOrder() throws {
		let context = try makeContext()
		let nodes = [insertNode(1, latitude: 42, in: context), insertNode(2, latitude: 40, in: context)]
		#expect(NodeListSort.distance.apply(to: nodes, origin: nil, context: context).map(\.num) == [1, 2])
	}
}
