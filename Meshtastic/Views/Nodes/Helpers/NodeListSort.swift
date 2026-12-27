//
//  NodeListSort.swift
//  Meshtastic
//

import CoreLocation
import SwiftData

/// How the node list is ordered. The connected radio and favorites stay on top whichever is
/// picked; the order applies within the favorites and within the rest.
enum NodeListSort: String, CaseIterable, Identifiable {
	case lastHeard
	case name
	case distance
	case hopsAway

	static let storageKey = UserDefaults.Keys.nodeListSort.rawValue

	var id: String { rawValue }

	var title: String {
		switch self {
		case .lastHeard: return String(localized: "Last Heard", comment: "Node list sort order")
		case .name: return String(localized: "Name", comment: "Node list sort order")
		case .distance: return String(localized: "Distance", comment: "Node list sort order")
		case .hopsAway: return String(localized: "Hops Away", comment: "Node list sort order")
		}
	}

	var systemImage: String {
		switch self {
		case .lastHeard: return "clock"
		case .name: return "textformat"
		case .distance: return "ruler"
		case .hopsAway: return "point.3.connected.trianglepath.dotted"
		}
	}

	/// Sorts by `key`, reading it once per item. Items with no key go last, and items that
	/// compare equal keep the order they came in.
	static func ordered<Item, Key>(
		_ items: [Item],
		key: (Item) -> Key?,
		areInIncreasingOrder: (Key, Key) -> Bool
	) -> [Item] {
		let keyed = items.enumerated().map { (offset: $0.offset, item: $0.element, key: key($0.element)) }
		return keyed.sorted { lhs, rhs in
			switch (lhs.key, rhs.key) {
			case let (left?, right?):
				if areInIncreasingOrder(left, right) { return true }
				if areInIncreasingOrder(right, left) { return false }
				return lhs.offset < rhs.offset
			case (_?, nil): return true
			case (nil, _?): return false
			case (nil, nil): return lhs.offset < rhs.offset
			}
		}
		.map(\.item)
	}

	/// Applies this order to `nodes`, which arrive most recently heard first.
	///
	/// - Parameter origin: Where distance is measured from. Without one, distance keeps the
	///   last heard order.
	func apply(to nodes: [NodeInfoEntity], origin: CLLocationCoordinate2D?, context: ModelContext) -> [NodeInfoEntity] {
		switch self {
		case .lastHeard:
			return nodes
		case .name:
			return Self.ordered(nodes, key: { $0.user?.displayLongName }) {
				$0.localizedStandardCompare($1) == .orderedAscending
			}
		case .hopsAway:
			return Self.ordered(nodes, key: { $0.hopsAway >= 0 ? $0.hopsAway : nil }, areInIncreasingOrder: <)
		case .distance:
			guard let origin, CLLocationCoordinate2DIsValid(origin) else { return nodes }
			let start = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
			let positions = NodeInfoEntity.latestPositions(for: nodes, context: context)
			return Self.ordered(nodes, key: { node -> CLLocationDistance? in
				guard let coordinate = positions[node.persistentModelID]?.nodeCoordinate else { return nil }
				return start.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
			}, areInIncreasingOrder: <)
		}
	}
}
