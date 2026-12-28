//
//  LinkProfile.swift
//  Meshtastic
//
//  The ground between two radios seen from the side, and whether it leaves room for the signal.
//  Terrain and the earth's curve only: buildings and trees aren't in the elevation data.
//

import CoreLocation
import Foundation

/// How much room the ground leaves around the straight line between two antennas.
enum LinkVerdict: Equatable, Sendable {
	/// At least 60% of the first Fresnel zone is free along the whole path.
	case clear
	/// The antennas can see each other, but the ground reaches into the zone.
	case partlyBlocked
	/// The ground is higher than the line between the antennas.
	case blocked
}

/// Ground heights at even steps from one end of a link to the other.
struct LinkProfile: Equatable, Sendable {

	struct Point: Equatable, Sendable {
		/// From the first end, meters.
		let distance: Double
		/// Ground height plus how far the earth curves up between the two ends, meters.
		let ground: Double
		/// Height of the straight line between the antennas, meters.
		let line: Double
		/// Radius of the first Fresnel zone, meters.
		let zone: Double

		/// Room between the line and the ground. Negative when the ground is higher.
		var clearance: Double { line - ground }
		/// How far the ground reaches into the part of the zone that has to stay free.
		var shortfall: Double { LinkProfile.freeZoneShare * zone - clearance }
	}

	struct Result: Equatable, Sendable {
		let verdict: LinkVerdict
		let points: [Point]
		/// Where the ground is most in the way.
		let tightest: Point
	}

	/// The share of the first Fresnel zone that has to stay free for a link to act as if nothing is there.
	static let freeZoneShare = 0.6
	/// Radio waves bend slightly toward the ground, as if the earth were a third larger.
	static let effectiveEarthRadius = 6_371_000.0 * 4 / 3
	/// Shorter than this, both ends fall in the same terrain sample.
	static let minimumDistance = 50.0
	/// The longest link the terrain is fetched for.
	static let maximumDistance = 300_000.0
	private static let step = 25.0
	private static let pointCounts = 41...1_001

	let distance: Double
	/// Ground height at each step, meters above sea level. At least three.
	let heights: [Double]
	let frequencyMHz: Double

	/// The ground, line and zone with an antenna at each end this many meters above the ground.
	func check(startHeight: Double, endHeight: Double) -> Result {
		let points = points(startHeight: startHeight, endHeight: endHeight)
		// Both ends sit on their antennas, so only the ground between them counts.
		let between = points.dropFirst().dropLast()
		let tightest = between.max { $0.shortfall < $1.shortfall } ?? points[0]
		let verdict: LinkVerdict
		if between.contains(where: { $0.clearance < 0 }) {
			verdict = .blocked
		} else {
			// A hair of tolerance, so a height this type worked out itself reads as clear.
			verdict = tightest.shortfall > 0.001 ? .partlyBlocked : .clear
		}
		return Result(verdict: verdict, points: points, tightest: tightest)
	}

	/// How high the first antenna has to be for a clear link, with the second left where it is.
	func startHeightToClear(startHeight: Double, endHeight: Double) -> Double {
		startHeight + raise(startHeight: startHeight, endHeight: endHeight) { 1 - $0 / distance }
	}

	/// How high the second antenna has to be for a clear link, with the first left where it is.
	func endHeightToClear(startHeight: Double, endHeight: Double) -> Double {
		endHeight + raise(startHeight: startHeight, endHeight: endHeight) { $0 / distance }
	}

	/// How much both antennas have to go up together for a clear link.
	func raiseOfBothToClear(startHeight: Double, endHeight: Double) -> Double {
		raise(startHeight: startHeight, endHeight: endHeight) { _ in 1 }
	}

	/// Raising one end by a meter raises the line by `share` of a meter at each distance.
	private func raise(startHeight: Double, endHeight: Double, share: (Double) -> Double) -> Double {
		points(startHeight: startHeight, endHeight: endHeight).dropFirst().dropLast()
			.map { max(0, $0.shortfall) / share($0.distance) }
			.max() ?? 0
	}

	private func points(startHeight: Double, endHeight: Double) -> [Point] {
		let wavelength = 299.792458 / frequencyMHz
		let startLine = heights[0] + startHeight
		let endLine = heights[heights.count - 1] + endHeight
		return heights.indices.map { index in
			let share = Double(index) / Double(heights.count - 1)
			let fromStart = distance * share
			let toEnd = distance - fromStart
			return Point(
				distance: fromStart,
				ground: heights[index] + fromStart * toEnd / (2 * Self.effectiveEarthRadius),
				line: startLine + (endLine - startLine) * share,
				zone: (wavelength * fromStart * toEnd / distance).squareRoot()
			)
		}
	}
}

extension LinkProfile {

	/// Evenly spaced coordinates on the shortest path over the earth, both ends included.
	static func path(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> [CLLocationCoordinate2D] {
		let distance = start.distance(from: end)
		let count = min(max(Int(distance / step) + 1, pointCounts.lowerBound), pointCounts.upperBound)
		let a = unitVector(start)
		let b = unitVector(end)
		let angle = acos(min(max(a.x * b.x + a.y * b.y + a.z * b.z, -1), 1))
		return (0..<count).map { index in
			let share = Double(index) / Double(count - 1)
			// For ends a few meters apart the angle is too small to divide by.
			let fromStart = angle > 1e-9 ? sin((1 - share) * angle) / sin(angle) : 1 - share
			let fromEnd = angle > 1e-9 ? sin(share * angle) / sin(angle) : share
			let x = fromStart * a.x + fromEnd * b.x
			let y = fromStart * a.y + fromEnd * b.y
			let z = fromStart * a.z + fromEnd * b.z
			return CLLocationCoordinate2D(
				latitude: atan2(z, (x * x + y * y).squareRoot()) * 180 / .pi,
				longitude: atan2(y, x) * 180 / .pi
			)
		}
	}

	/// Reads the ground between two coordinates from downloaded offline terrain, the cache or the network.
	static func load(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, frequencyMHz: Double) async throws -> LinkProfile {
		let path = path(from: start, to: end)
		let offlineSources = await OfflineMapManager.shared.terrainSources()
		let terrain = try await CoverageTerrainLoader.load(along: path, offlineSources: offlineSources)
		return LinkProfile(
			distance: start.distance(from: end),
			heights: path.map { terrain.blendedElevation(latitude: $0.latitude, longitude: $0.longitude) },
			frequencyMHz: frequencyMHz
		)
	}

	private static func unitVector(_ coordinate: CLLocationCoordinate2D) -> (x: Double, y: Double, z: Double) {
		let latitude = coordinate.latitude * .pi / 180
		let longitude = coordinate.longitude * .pi / 180
		return (cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
	}
}
