//
//  MapRegionFittingTests.swift
//  MeshtasticTests
//

import MapKit
import Testing
@testable import Meshtastic

@Suite("Map region fitting")
struct MapRegionFittingTests {

	private func point(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D {
		CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
	}

	@Test func noCoordinatesGiveNoRegion() {
		#expect(MKCoordinateRegion.fitting([]) == nil)
	}

	@Test func oneNodeIsShownWithItsSurroundings() throws {
		let region = try #require(MKCoordinateRegion.fitting([point(47.6, -122.4)]))
		#expect(region.center.latitude == 47.6)
		#expect(region.center.longitude == -122.4)
		#expect(region.span.latitudeDelta == 0.02)
		#expect(region.span.longitudeDelta == 0.02)
	}

	@Test func everyNodeFitsWithRoomAround() throws {
		let region = try #require(MKCoordinateRegion.fitting([point(47, -123), point(48, -121), point(47.5, -122.9)]))
		#expect(abs(region.center.latitude - 47.5) < 0.000_1)
		#expect(abs(region.center.longitude + 122) < 0.000_1)
		#expect(region.span.latitudeDelta > 1)
		#expect(region.span.longitudeDelta > 2)
	}

	@Test func nodesAcrossThe180thMeridianStayTogether() throws {
		let region = try #require(MKCoordinateRegion.fitting([point(-17, 179), point(-18, -178)]))
		#expect(abs(region.center.longitude + 179.5) < 0.000_1)
		#expect(region.span.longitudeDelta < 5)
	}

	@Test func aWorldwideMeshStaysWithinWhatTheMapAccepts() throws {
		let region = try #require(MKCoordinateRegion.fitting([point(80, -170), point(-80, 0), point(0, 100)]))
		#expect(region.span.latitudeDelta <= 170)
		#expect(region.span.longitudeDelta <= 350)
		#expect((-180...180).contains(region.center.longitude))
	}
}
