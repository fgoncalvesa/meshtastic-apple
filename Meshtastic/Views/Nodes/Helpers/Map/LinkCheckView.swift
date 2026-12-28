//
//  LinkCheckView.swift
//  Meshtastic
//
//  Checks whether the ground gets in the way between two radios. Either end can be a node, the
//  phone, or a spot picked on the map, and the antenna heights can be tried out.
//

import Charts
import CoreLocation
import MapKit
import OSLog
@preconcurrency import SwiftData
import SwiftUI

/// One end of the link.
struct LinkEnd: Equatable {
	enum Source: Hashable {
		case node(Int64)
		case myLocation
		case map
	}

	var source: Source
	var name: String
	var latitude: Double
	var longitude: Double
	/// How far off an approximate shared location may be, meters. Nil when it is exact.
	var uncertainty: Double?
	/// Antenna height above the ground, meters.
	var antennaHeight = LinkEnd.handheldHeight

	static let handheldHeight = 2.0
	/// Routers and base stations are usually up on something.
	static let fixedHeight = 10.0

	var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }

	static func antennaHeight(for role: DeviceRoles?) -> Double {
		switch role {
		case .router, .routerLate, .clientBase: return fixedHeight
		default: return handheldHeight
		}
	}

	/// A node at its latest position, or nil when it hasn't shared one.
	@MainActor
	static func node(_ node: NodeInfoEntity, position: PositionEntity?) -> LinkEnd? {
		guard let position, let coordinate = position.nodeCoordinate else { return nil }
		return LinkEnd(
			source: .node(node.num),
			name: node.user?.displayLongName ?? node.num.toHex(),
			latitude: coordinate.latitude,
			longitude: coordinate.longitude,
			uncertainty: position.isPreciseLocation ? nil : PositionPrecision(rawValue: Int(position.precisionBits))?.precisionMeters,
			antennaHeight: antennaHeight(for: DeviceRoles(rawValue: Int(node.user?.role ?? 0)))
		)
	}

	@MainActor
	static var myLocation: LinkEnd? {
		guard let coordinate = LocationsHandler.currentLocation else { return nil }
		return LinkEnd(
			source: .myLocation,
			name: String(localized: "My Location"),
			latitude: coordinate.latitude,
			longitude: coordinate.longitude
		)
	}
}

struct LinkCheckView: View {

	private enum Phase: Equatable {
		case idle
		case loading
		case loaded(LinkProfile)
		case tooClose
		case tooFar
		case failed
	}

	/// What the terrain is read for. A new antenna height doesn't change it.
	private struct Request: Equatable {
		var start: [Double]?
		var end: [Double]?
		var attempt: Int
	}

	/// The node the check was opened from.
	let node: NodeInfoEntity

	@Environment(\.dismiss) private var dismiss
	@Environment(\.modelContext) private var context
	@EnvironmentObject private var accessoryManager: AccessoryManager

	@State private var start: LinkEnd?
	@State private var end: LinkEnd?
	@State private var phase: Phase = .idle
	@State private var attempt = 0
	@State private var hasSeeded = false
	@State private var frequencyMHz = SitePlannerParameters().txFrequencyMHz

	private var request: Request {
		Request(
			start: start.map { [$0.latitude, $0.longitude] },
			end: end.map { [$0.latitude, $0.longitude] },
			attempt: attempt
		)
	}

	var body: some View {
		SheetNavigationStack {
			Form {
				resultSection
				endSection(title: "From", end: $start)
				endSection(title: "To", end: $end)
				Section {
				} footer: {
					Text("Checks hills and the earth's curve, not buildings or trees. Terrain data © [Mapterhorn](https://mapterhorn.com/attribution)")
				}
			}
			.navigationTitle("Check Link")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button {
						dismiss()
					} label: {
						Image(systemName: "xmark")
					}
					.accessibilityLabel(String(localized: "Close", comment: "VoiceOver label for the close button"))
				}
			}
			.onAppear(perform: seed)
			.task(id: request) { await load() }
		}
	}

	// MARK: - Result

	@ViewBuilder private var resultSection: some View {
		Section {
			switch phase {
			case .idle:
				Text("Choose both ends of the link to see the ground between them.")
					.foregroundStyle(.secondary)
			case .loading:
				HStack(spacing: 12) {
					ProgressView()
					Text("Reading the terrain…")
				}
			case .tooClose:
				Text("These two places are too close together to check. Pick places at least \(LinkText.height(LinkProfile.minimumDistance)) apart.")
			case .tooFar:
				Text("These two places are too far apart to check. Pick places within \(LinkText.distance(LinkProfile.maximumDistance)) of each other.")
			case .failed:
				Text("Couldn't download the terrain between these places. Check your internet connection and try again.")
				Button("Try Again") { attempt += 1 }
			case let .loaded(profile):
				if let start, let end {
					let result = profile.check(startHeight: start.antennaHeight, endHeight: end.antennaHeight)
					LinkVerdictRow(verdict: result.verdict, distance: profile.distance)
					LinkProfileChart(result: result, startName: start.name, endName: end.name)
					AntennaHeightSlider(place: start.name, meters: antennaHeight($start))
					AntennaHeightSlider(place: end.name, meters: antennaHeight($end))
					if result.verdict != .clear {
						Text(problem(result, start: start, end: end))
						Text(advice(profile, start: start, end: end))
					}
					if let uncertainty = [start.uncertainty, end.uncertainty].compactMap({ $0 }).max() {
						Label {
							Text("A shared location here is approximate and may be off by \(LinkText.distance(uncertainty)). Use Pick on Map to set the exact spot.")
						} icon: {
							Image(systemName: "exclamationmark.triangle.fill")
								.foregroundStyle(Color.warningText)
						}
						.font(.subheadline)
					}
				}
			}
		}
	}

	private func problem(_ result: LinkProfile.Result, start: LinkEnd, end: LinkEnd) -> String {
		let place = LinkText.distance(result.tightest.distance)
		if result.verdict == .blocked {
			let height = LinkText.height(max(1, -result.tightest.clearance))
			return String(localized: "The ground \(place) from \(start.name) is \(height) too high for the antennas to see each other.")
		}
		return String(localized: "The antennas can see each other, but the ground \(place) from \(start.name) is close enough to weaken the signal.")
	}

	/// What would clear the path: raising the end that needs less, raising both, or neither.
	private func advice(_ profile: LinkProfile, start: LinkEnd, end: LinkEnd) -> String {
		let maximum = AntennaHeightSlider.maximumMeters
		let one = [
			(name: start.name, now: start.antennaHeight, needed: profile.startHeightToClear(startHeight: start.antennaHeight, endHeight: end.antennaHeight)),
			(name: end.name, now: end.antennaHeight, needed: profile.endHeightToClear(startHeight: start.antennaHeight, endHeight: end.antennaHeight))
		]
			.filter { $0.needed <= maximum }
			.min { $0.needed - $0.now < $1.needed - $1.now }
		let raise = profile.raiseOfBothToClear(startHeight: start.antennaHeight, endHeight: end.antennaHeight)
		let both = max(start.antennaHeight, end.antennaHeight) + raise <= maximum ? AntennaHeightSlider.roundedUp(raise) : nil
		switch (one, both) {
		case let (one?, both?):
			return String(localized: "Raising the antenna at \(one.name) to \(AntennaHeightSlider.roundedUp(one.needed)), or both antennas by \(both), would clear the path.")
		case let (one?, nil):
			return String(localized: "Raising the antenna at \(one.name) to \(AntennaHeightSlider.roundedUp(one.needed)) would clear the path.")
		case let (nil, both?):
			return String(localized: "Raising both antennas by \(both) would clear the path.")
		case (nil, nil):
			return String(localized: "Raising the antennas to \(LinkText.height(maximum)) wouldn't clear the path. Another radio in between could carry messages across.")
		}
	}

	private func antennaHeight(_ end: Binding<LinkEnd?>) -> Binding<Double> {
		Binding(
			get: { end.wrappedValue?.antennaHeight ?? LinkEnd.handheldHeight },
			set: { end.wrappedValue?.antennaHeight = $0 }
		)
	}

	// MARK: - Ends

	private func endSection(title: LocalizedStringKey, end: Binding<LinkEnd?>) -> some View {
		Section {
			NavigationLink {
				LinkEndPicker(selection: end)
			} label: {
				LabeledContent("Location") {
					Text(end.wrappedValue?.name ?? String(localized: "Choose"))
				}
			}
			NavigationLink {
				LinkSpotPicker(start: end.wrappedValue?.coordinate ?? node.latestPosition?.nodeCoordinate) { coordinate in
					place(end, at: coordinate)
				}
			} label: {
				Label("Pick on Map", systemImage: "mappin.and.ellipse")
			}
		} header: {
			Text(title)
		}
	}

	/// Moves an end to a spot on the map. A node keeps its name and height, since this is usually to
	/// correct where it is.
	private func place(_ end: Binding<LinkEnd?>, at coordinate: CLLocationCoordinate2D) {
		if var moved = end.wrappedValue, case .node = moved.source {
			moved.latitude = coordinate.latitude
			moved.longitude = coordinate.longitude
			moved.uncertainty = nil
			end.wrappedValue = moved
		} else {
			end.wrappedValue = LinkEnd(
				source: .map,
				name: String(localized: "Spot on Map"),
				latitude: coordinate.latitude,
				longitude: coordinate.longitude,
				antennaHeight: end.wrappedValue?.antennaHeight ?? LinkEnd.handheldHeight
			)
		}
	}

	// MARK: - Loading

	/// Opens with the connected radio at one end and the node at the other.
	private func seed() {
		guard !hasSeeded else { return }
		hasSeeded = true
		let connected = accessoryManager.activeDeviceNum.flatMap { getNodeInfo(id: $0, context: context) }
		if let loRaConfig = connected?.loRaConfig {
			// The slot only moves the frequency within its band, which hardly changes the zone.
			frequencyMHz = SitePlannerParameters.prefilled(name: "", coordinate: nil, loRaConfig: loRaConfig, primaryChannelName: "LongFast").txFrequencyMHz
		}
		let opened = LinkEnd.node(node, position: node.latestPosition)
		if let connected, connected.num != node.num {
			start = LinkEnd.node(connected, position: connected.latestPosition) ?? .myLocation
			end = opened
		} else if connected != nil {
			start = opened
		} else {
			start = .myLocation
			end = opened
		}
	}

	private func load() async {
		guard let start, let end else {
			phase = .idle
			return
		}
		let distance = start.coordinate.distance(from: end.coordinate)
		guard distance >= LinkProfile.minimumDistance else {
			phase = .tooClose
			return
		}
		guard distance <= LinkProfile.maximumDistance else {
			phase = .tooFar
			return
		}
		phase = .loading
		do {
			let profile = try await LinkProfile.load(from: start.coordinate, to: end.coordinate, frequencyMHz: frequencyMHz)
			guard !Task.isCancelled else { return }
			phase = .loaded(profile)
		} catch {
			// A newer pair of ends replaced this one; its own load sets the phase.
			guard !Task.isCancelled else { return }
			Logger.services.error("🗺️ [Link Check] Terrain failed: \(error.localizedDescription, privacy: .public)")
			phase = .failed
		}
	}
}

// MARK: - Text

private enum LinkText {
	static func distance(_ meters: Double) -> String {
		let formatter = MKDistanceFormatter()
		formatter.unitStyle = .abbreviated
		return unbroken(formatter.string(fromDistance: meters))
	}

	/// A height in whole meters, or feet where distances are in miles.
	static func height(_ meters: Double) -> String {
		unbroken(Measurement(value: meters, unit: UnitLength.meters).converted(to: heightUnit)
			.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))))
	}

	/// Keeps a number and its unit on one line.
	private static func unbroken(_ text: String) -> String {
		text.replacingOccurrences(of: " ", with: "\u{00A0}")
	}

	static var heightUnit: UnitLength { Locale.current.measurementSystem == .metric ? .meters : .feet }
}

// MARK: - Verdict

struct LinkVerdictRow: View {
	let verdict: LinkVerdict
	/// Meters.
	let distance: Double

	var body: some View {
		HStack(spacing: 12) {
			Image(systemName: symbol)
				.font(.title)
				.foregroundStyle(color)
				.accessibilityHidden(true)
			VStack(alignment: .leading) {
				Text(title)
					.font(.headline)
				Text("\(LinkText.distance(distance)) apart")
					.font(.subheadline)
					.foregroundStyle(.secondary)
			}
		}
		.accessibilityElement(children: .combine)
	}

	private var title: LocalizedStringKey {
		switch verdict {
		case .clear: return "Clear"
		case .partlyBlocked: return "Partly blocked"
		case .blocked: return "Blocked"
		}
	}

	private var symbol: String {
		switch verdict {
		case .clear: return "checkmark.circle.fill"
		case .partlyBlocked: return "exclamationmark.triangle.fill"
		case .blocked: return "xmark.octagon.fill"
		}
	}

	private var color: Color {
		switch verdict {
		case .clear: return .successText
		case .partlyBlocked: return .warningText
		case .blocked: return .errorText
		}
	}
}

// MARK: - Side view

/// The ground from one end to the other, the line between the antennas and the zone around it.
struct LinkProfileChart: View {
	let result: LinkProfile.Result
	let startName: String
	let endName: String

	private static let shownPoints = 160

	var body: some View {
		let heightUnit = LinkText.heightUnit
		let distanceUnit: UnitLength = heightUnit == .meters ? .kilometers : .miles
		let points = shown
		let bottom = length(points.map(\.ground).min() ?? 0, in: heightUnit)
		let top = length(points.map { max($0.ground, $0.line + $0.zone) }.max() ?? 1, in: heightUnit)
		let margin = max((top - bottom) * 0.1, 1)

		VStack(alignment: .leading, spacing: 4) {
			Chart {
				ForEach(points, id: \.distance) { point in
					AreaMark(
						x: .value("Distance", length(point.distance, in: distanceUnit)),
						yStart: .value("Zone bottom", length(point.line - point.zone, in: heightUnit)),
						yEnd: .value("Zone top", length(point.line + point.zone, in: heightUnit)),
						series: .value("Part", "zone")
					)
					.foregroundStyle(Color.blue.opacity(0.35))
				}
				ForEach(points, id: \.distance) { point in
					AreaMark(
						x: .value("Distance", length(point.distance, in: distanceUnit)),
						yStart: .value("Bottom", bottom - margin),
						yEnd: .value("Ground", length(point.ground, in: heightUnit)),
						series: .value("Part", "ground")
					)
					.foregroundStyle(Color.brown)
				}
				ForEach([points.first, points.last].compactMap { $0 }, id: \.distance) { point in
					LineMark(
						x: .value("Distance", length(point.distance, in: distanceUnit)),
						y: .value("Line", length(point.line, in: heightUnit)),
						series: .value("Part", "line")
					)
					.foregroundStyle(Color.primary)
					.lineStyle(StrokeStyle(lineWidth: 2))
				}
			}
			.chartXScale(domain: 0...length(points.last?.distance ?? 1, in: distanceUnit))
			.chartYScale(domain: (bottom - margin)...(top + margin))
			.chartXAxisLabel(distanceUnit.symbol)
			.chartYAxisLabel(heightUnit.symbol)
			.frame(height: 200)
			// Larger axis numbers run into each other in a chart this tall.
			.dynamicTypeSize(...DynamicTypeSize.xxLarge)
			HStack(alignment: .firstTextBaseline) {
				Text(startName)
				Spacer()
				Text(endName)
					.multilineTextAlignment(.trailing)
			}
			.font(.caption)
			.foregroundStyle(.secondary)
			Text("The shaded band is the space the signal needs around the line.")
				.font(.caption)
				.foregroundStyle(.secondary)
		}
		.accessibilityElement(children: .ignore)
		.accessibilityLabel(String(localized: "Side view of the ground from \(startName) to \(endName)", comment: "VoiceOver label for the link check's terrain chart"))
	}

	/// Few enough points to draw smoothly while a slider moves, always with the ends and the tightest spot.
	private var shown: [LinkProfile.Point] {
		let step = max(1, result.points.count / Self.shownPoints)
		return result.points.enumerated().compactMap { index, point in
			index % step == 0 || index == result.points.count - 1 || point == result.tightest ? point : nil
		}
	}

	private func length(_ meters: Double, in unit: UnitLength) -> Double {
		Measurement(value: meters, unit: UnitLength.meters).converted(to: unit).value
	}
}

// MARK: - Antenna height

struct AntennaHeightSlider: View {
	let place: String
	@Binding var meters: Double

	static let maximumMeters = 50.0

	private static var unit: UnitLength { LinkText.heightUnit }

	/// The next whole meter or foot up, so the slider can be set to what the advice says.
	static func roundedUp(_ meters: Double) -> String {
		LinkText.height(Self.meters(shown(meters).rounded(.up)))
	}

	private static func shown(_ meters: Double) -> Double {
		Measurement(value: meters, unit: UnitLength.meters).converted(to: unit).value
	}

	private static func meters(_ shown: Double) -> Double {
		Measurement(value: shown, unit: unit).converted(to: .meters).value
	}

	var body: some View {
		// Rounded up, so any height the advice offers is on the slider.
		let range = 1...Self.shown(Self.maximumMeters).rounded(.up)
		// Rounded here rather than with the slider's own steps, which draw a mark for every foot.
		let shown = Binding<Double>(
			get: { Self.shown(meters).rounded() },
			set: { meters = Self.meters($0.rounded()) }
		)
		VStack(alignment: .leading) {
			LabeledContent("Antenna height at \(place)") {
				Text(LinkText.height(meters))
					.monospacedDigit()
			}
			.accessibilityHidden(true)
			Slider(value: shown, in: range) {
				Text("Antenna height at \(place)")
			}
			.accessibilityValue(LinkText.height(meters))
			.accessibilityAdjustableAction { direction in
				switch direction {
				case .increment: shown.wrappedValue = min(shown.wrappedValue + 1, range.upperBound)
				case .decrement: shown.wrappedValue = max(shown.wrappedValue - 1, range.lowerBound)
				@unknown default: break
				}
			}
		}
	}
}

// MARK: - Choosing an end

/// The phone and every node that has shared a position.
private struct LinkEndPicker: View {
	@Binding var selection: LinkEnd?

	@Environment(\.dismiss) private var dismiss
	@Environment(\.modelContext) private var context

	@State private var search = ""
	@State private var ends: [LinkEnd] = []

	private var matches: [LinkEnd] {
		let text = search.trimmingCharacters(in: .whitespaces)
		return text.isEmpty ? ends : ends.filter { $0.name.localizedCaseInsensitiveContains(text) }
	}

	var body: some View {
		List {
			if search.isEmpty, let myLocation = LinkEnd.myLocation {
				Section {
					row(myLocation)
				}
			}
			Section {
				ForEach(matches, id: \.source) { row($0) }
			} header: {
				Text("Nodes")
			} footer: {
				if ends.isEmpty {
					Text("No node has shared a position yet. Go back and use Pick on Map instead.")
				}
			}
		}
		.searchable(text: $search)
		.navigationTitle("Location")
		.navigationBarTitleDisplayMode(.inline)
		.onAppear(perform: loadNodes)
	}

	private func row(_ end: LinkEnd) -> some View {
		Button {
			selection = end
			dismiss()
		} label: {
			HStack {
				if case .myLocation = end.source {
					Label(end.name, systemImage: "location.fill")
				} else {
					Text(end.name)
				}
				Spacer()
				if selection?.source == end.source {
					Image(systemName: "checkmark")
						.foregroundStyle(Color.accentColor)
						.accessibilityHidden(true)
				}
			}
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(selection?.source == end.source ? .isSelected : [])
	}

	private func loadNodes() {
		guard let nodes = try? context.fetch(FetchDescriptor<NodeInfoEntity>()) else { return }
		let positions = NodeInfoEntity.latestPositions(for: nodes, context: context)
		ends = nodes
			.sorted { ($0.favorite ? 0 : 1, $0.user?.displayLongName.lowercased() ?? "") < ($1.favorite ? 0 : 1, $1.user?.displayLongName.lowercased() ?? "") }
			.compactMap { LinkEnd.node($0, position: positions[$0.persistentModelID]) }
	}
}

/// A satellite map moved under a fixed crosshair, so a rooftop can be picked exactly.
private struct LinkSpotPicker: View {
	let onPick: (CLLocationCoordinate2D) -> Void

	@Environment(\.dismiss) private var dismiss
	@State private var camera: MapCameraPosition
	@State private var center: CLLocationCoordinate2D?

	init(start: CLLocationCoordinate2D?, onPick: @escaping (CLLocationCoordinate2D) -> Void) {
		self.onPick = onPick
		let start = start ?? LocationsHandler.currentLocation
		_camera = State(initialValue: start.map {
			.region(MKCoordinateRegion(center: $0, latitudinalMeters: 800, longitudinalMeters: 800))
		} ?? .automatic)
		_center = State(initialValue: start)
	}

	var body: some View {
		Map(position: $camera, interactionModes: [.pan, .zoom])
			.mapStyle(.hybrid(elevation: .flat))
			.onMapCameraChange(frequency: .continuous) { center = $0.region.center }
			.overlay {
				Image(systemName: "plus")
					.font(.title.weight(.semibold))
					.foregroundStyle(.white)
					.shadow(color: .black, radius: 2)
					.allowsHitTesting(false)
					.accessibilityHidden(true)
			}
			.safeAreaInset(edge: .bottom) {
				VStack(spacing: 8) {
					Text("Move the map so the cross is over the antenna.")
						.font(.subheadline)
						.multilineTextAlignment(.center)
					Button {
						if let center { onPick(center) }
						dismiss()
					} label: {
						Text("Use This Spot")
							.frame(maxWidth: .infinity)
					}
					.buttonStyle(.borderedProminent)
					.controlSize(.large)
					.disabled(center == nil)
				}
				.padding()
				.background(.regularMaterial)
			}
			.navigationTitle("Pick on Map")
			.navigationBarTitleDisplayMode(.inline)
	}
}
