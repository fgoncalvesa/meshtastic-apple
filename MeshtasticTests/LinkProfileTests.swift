// LinkProfileTests.swift
// MeshtasticTests
//
// The link check: the path between two places, the ground and zone along it, the verdict, and the
// antenna height that would clear it.

import CoreLocation
import Foundation
import Testing
@testable import Meshtastic

@Suite("LinkProfile")
struct LinkProfileTests {

	/// 10 km with a point every 100 m.
	private func profile(_ height: (Double) -> Double) -> LinkProfile {
		LinkProfile(distance: 10_000, heights: (0...100).map { height(Double($0) * 100) }, frequencyMHz: 906.875)
	}

	/// Ground at 100 m with a hill in the middle.
	private func hill(_ top: Double) -> LinkProfile {
		profile { (4_500...5_500).contains($0) ? top : 100 }
	}

	@Test func zoneAndCurveMatchTheTextbook() throws {
		let middle = try #require(profile { _ in 0 }.check(startHeight: 0, endHeight: 0).points.first { $0.distance == 5_000 })
		// 17.32 * sqrt(5 * 5 / (0.906875 * 10)) and 5 * 5 / (12.74 * 4 / 3).
		#expect(abs(middle.zone - 28.75) < 0.1)
		#expect(abs(middle.ground - 1.47) < 0.02)
	}

	@Test func highAntennasOverFlatGroundAreClear() {
		#expect(profile { _ in 100 }.check(startHeight: 30, endHeight: 30).verdict == .clear)
	}

	@Test func lowAntennasOverFlatGroundArePartlyBlocked() {
		#expect(profile { _ in 100 }.check(startHeight: 5, endHeight: 5).verdict == .partlyBlocked)
	}

	@Test func aHillAboveTheLineBlocks() {
		let result = hill(150).check(startHeight: 10, endHeight: 10)
		#expect(result.verdict == .blocked)
		#expect((4_500...5_500).contains(result.tightest.distance))
		#expect(result.tightest.clearance < 0)
	}

	@Test func theSuggestedHeightClearsThePathAndALittleLessDoesNot() {
		let link = hill(110)
		let start = link.startHeightToClear(startHeight: 10, endHeight: 10)
		let end = link.endHeightToClear(startHeight: 10, endHeight: 10)
		#expect(start > 10 && end > 10)
		#expect(link.check(startHeight: start, endHeight: 10).verdict == .clear)
		#expect(link.check(startHeight: 10, endHeight: end).verdict == .clear)
		#expect(link.check(startHeight: start - 1, endHeight: 10).verdict != .clear)
	}

	@Test func raisingBothNeedsLessThanRaisingOne() {
		let link = hill(110)
		let both = link.raiseOfBothToClear(startHeight: 10, endHeight: 10)
		#expect(both > 0)
		#expect(both < link.startHeightToClear(startHeight: 10, endHeight: 10) - 10)
		#expect(link.check(startHeight: 10 + both, endHeight: 10 + both).verdict == .clear)
	}

	@Test func aClearLinkNeedsNoRaise() {
		#expect(profile { _ in 100 }.startHeightToClear(startHeight: 30, endHeight: 30) == 30)
	}

	@Test func pathRunsEvenlyBetweenItsEnds() throws {
		let start = CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3)
		let end = CLLocationCoordinate2D(latitude: 47.65, longitude: -122.2)
		let path = LinkProfile.path(from: start, to: end)
		let first = try #require(path.first)
		let last = try #require(path.last)
		#expect(first.distance(from: start) < 0.1)
		#expect(last.distance(from: end) < 0.1)
		let steps = zip(path, path.dropFirst()).map { $0.distance(from: $1) }
		#expect((steps.max() ?? 0) - (steps.min() ?? 0) < 0.5)
		#expect((steps.max() ?? 0) <= 26)
	}

	@Test func pathCrossesTheDateLineTheShortWay() {
		let path = LinkProfile.path(
			from: CLLocationCoordinate2D(latitude: -17, longitude: 179.9),
			to: CLLocationCoordinate2D(latitude: -17, longitude: -179.9)
		)
		#expect(path.allSatisfy { abs($0.longitude) >= 179.89 })
	}

	// MARK: - Terrain

	/// A tile whose height is its column, offset so the next tile carries on from it.
	private func ramp(offset: Float) -> CoverageTerrain.Tile {
		CoverageTerrain.Tile(size: 256, elevations: (0..<(256 * 256)).map { Float($0 % 256) + offset })
	}

	@Test func blendedElevationClimbsASlopeWithoutSteps() {
		let terrain = CoverageTerrain(zoom: 12, tiles: [
			.init(x: 655, y: 1428): ramp(offset: 0),
			.init(x: 656, y: 1428): ramp(offset: 256)
		])
		let west = TerrainStore.tileBounds(z: 12, x: 655, y: 1428)
		let latitude = (west.minLat + west.maxLat) / 2
		let perSample = (west.maxLon - west.minLon) / 256
		// Across the edge between the tiles, a quarter of a sample at a time.
		let heights = (-8...8).map { terrain.blendedElevation(latitude: latitude, longitude: west.maxLon + Double($0) * perSample / 4) }
		for (low, high) in zip(heights, heights.dropFirst()) {
			#expect(abs(high - low - 0.25) < 0.01)
		}
	}

	@Test func aPathOnlyLoadsTheTilesItCrosses() {
		let path = LinkProfile.path(
			from: CLLocationCoordinate2D(latitude: 47.6, longitude: -122.3),
			to: CLLocationCoordinate2D(latitude: 47.6, longitude: -121.9)
		)
		let keys = CoverageTerrainLoader.tileKeys(along: path, zoom: 12)
		#expect(Set(keys).count == keys.count)
		#expect((5...7).contains(keys.count))
	}

	@Test func routersAndBasesStartHigher() {
		#expect(LinkEnd.antennaHeight(for: .clientBase) == LinkEnd.fixedHeight)
		#expect(LinkEnd.antennaHeight(for: .router) == LinkEnd.fixedHeight)
		#expect(LinkEnd.antennaHeight(for: .client) == LinkEnd.handheldHeight)
		#expect(LinkEnd.antennaHeight(for: nil) == LinkEnd.handheldHeight)
	}
}
