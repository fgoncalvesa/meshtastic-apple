//
//  MapRegionFitting.swift
//  Meshtastic
//

import MapKit

extension MKCoordinateRegion {
	/// The region that shows every coordinate with some room around them, or `nil` when there are none.
	/// Takes the short way round, so points on both sides of the 180th meridian don't show the whole world.
	static func fitting(_ coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion? {
		let latitudes = coordinates.map(\.latitude)
		let longitudes = coordinates.map(\.longitude).sorted()
		guard let south = latitudes.min(), let north = latitudes.max(),
			  let first = longitudes.first, let last = longitudes.last else { return nil }

		// The points span everything except the widest empty stretch between neighbors.
		var west = first
		var width = last - first
		for (left, right) in zip(longitudes, longitudes.dropFirst()) where 360 - (right - left) < width {
			west = right
			width = 360 - (right - left)
		}
		var centerLongitude = west + width / 2
		if centerLongitude > 180 { centerLongitude -= 360 }

		return MKCoordinateRegion(
			center: CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: centerLongitude),
			span: MKCoordinateSpan(
				latitudeDelta: min(max((north - south) * 1.4, 0.02), 170),
				longitudeDelta: min(max(width * 1.4, 0.02), 350)
			)
		)
	}
}
