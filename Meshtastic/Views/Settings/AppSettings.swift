import Foundation
import Combine
import SwiftUI
import SwiftProtobuf
import MapKit
import DatadogCore
import OSLog
import SwiftData

struct AppSettings: View {
	private var idiom: UIUserInterfaceIdiom { UIDevice.current.userInterfaceIdiom }
	@EnvironmentObject var accessoryManager: AccessoryManager
	@State var totalDownloadedTileSize = ""
	@State private var isPresentingCoreDataResetConfirm = false
	@State private var isPresentingSettingsResetConfirm = false
	@State private var isPresentingDeleteMapTilesConfirm = false
	@State private var isPresentingAppIconSheet = false
	@State private var isPresentingHiddenWords = false
	@State private var purgeStaleNodes: Bool = false
	@State private var showAutoConnect: Bool = false
	@AppStorage("purgeStaleNodeDays") private var  purgeStaleNodeDays: Double = 0
	@AppStorage("environmentEnableWeatherKit") private var  environmentEnableWeatherKit: Bool = true
	@AppStorage("enableAdministration") private var  enableAdministration: Bool = false
	@AppStorage("usageDataAndCrashReporting") private var usageDataAndCrashReporting: Bool = true
	// Node Layout Preferences
	@AppStorage("nodeListDensity") private var nodeListDensity: NodeListDensity = .standard
	@AppStorage(NodeListPreferences.shouldShowLocation.rawValue) private var shouldShowLocation = true
	@AppStorage(NodeListPreferences.shouldShowPower.rawValue) private var shouldShowPower = true
	@AppStorage(NodeListPreferences.shouldShowTelemetry.rawValue) private var shouldShowTelemetry = true
	@AppStorage(NodeListPreferences.shouldShowLastHeard.rawValue) private var shouldShowLastHeard = true
	@AppStorage(NodeListPreferences.lastHeardIsRelative.rawValue) private var lastHeardIsRelative = false
	@AppStorage(NodeListPreferences.shouldShowRole.rawValue) private var shouldShowRole = true
	@AppStorage(NodeListPreferences.shouldShowChannel.rawValue) private var shouldShowChannel = true
	@AppStorage(NodeListPreferences.shouldShowHops.rawValue) private var shouldShowHops = true
	@AppStorage(NodeListPreferences.shouldShowSignal.rawValue) private var shouldShowSignal = true
	@AppStorage("participateInDistributedTranslations") private var participateInDistributedTranslations = true

	let autoconnectBinding = Binding<Bool>(get: {
		return UserDefaults.autoconnectOnDiscovery
	}, set: { newValue in
		UserDefaults.autoconnectOnDiscovery = newValue
	})
	var body: some View {
		VStack {
			Form {
				Section(header: Text("App Settings")) {
					Button("Open Settings", systemImage: "gear") {
						// Get the settings URL and open it
						if let url = URL(string: UIApplication.openSettingsURLString) {
							UIApplication.shared.open(url)
						}
					}
					Toggle(isOn: $enableAdministration) {
						Label("Administration", systemImage: "gearshape.2")
						.labelStyle(.largeText)
					}
					Text("PKI based node administration, requires firmware version 2.5+")
						.foregroundStyle(.secondary)
						.font(.caption)
					Toggle(isOn: $usageDataAndCrashReporting) {
						Label("Usage and Crash Data", systemImage: "pencil.and.list.clipboard")
						.labelStyle(.largeText)
					}
					Text("Provide anonymous usage statistics and crash reports.")
						.foregroundStyle(.secondary)
						.font(.caption)
					if showAutoConnect {
						Toggle(isOn: autoconnectBinding) {
							Label("Automatically Connect", systemImage: "app.connected.to.app.below.fill")
							.labelStyle(.largeText)
						}
					}
#if targetEnvironment(macCatalyst)
					// App Icon Picker is disabled on macOS Catalyst
#else
					Button {
						isPresentingAppIconSheet.toggle()
					} label: {
						Label("App Icon", systemImage: "app")
					}
					.hostedSheet(isPresented: $isPresentingAppIconSheet) {
						AppIconPicker(isPresenting: self.$isPresentingAppIconSheet)
							.trackScreen(.appIconPicker)
							.presentationDetents([.medium])
					}
#endif
				}
				Section(header: Text("Messages")) {
					Button {
						isPresentingHiddenWords = true
					} label: {
						Label("Hidden Words", systemImage: "eye.slash")
					}
					.hostedSheet(isPresented: $isPresentingHiddenWords) {
						HiddenWordsEditor()
					}
				}
				Section(header: Text("Node Layout")) {
					List {
						Picker("Node List Density", selection: $nodeListDensity.animation()) {
							ForEach(NodeListDensity.allCases) { item in
								Text(item.description).tag(item)
							}
						}
						.pickerStyle(.segmented)
						if nodeListDensity == .compact {
							Toggle(isOn: $shouldShowPower) {
								Text("Power")
							}
							Toggle(isOn: $shouldShowLastHeard.animation()) {
								Text("Last Heard Time")
							}
							Toggle(isOn: $lastHeardIsRelative) {
								Text("Relative Last Heard Time")
							}
							.disabled(!shouldShowLastHeard)
							Toggle(isOn: $shouldShowLocation) {
								Text("Distance and Bearing")
							}
							Toggle(isOn: $shouldShowHops) {
								Text("Hops Away")
							}
							Toggle(isOn: $shouldShowSignal) {
								Text("Signal (Direct Only)")
							}
							Toggle(isOn: $shouldShowChannel) {
								Text("Channel")
							}
							Toggle(isOn: $shouldShowRole) {
								Text("Device Role")
							}
							Toggle(isOn: $shouldShowTelemetry) {
								Text("Log Icons")
							}
						}
						if nodeListDensity == .standard {
							Text("The Complete layout displays all available node data. Fields with no data are automatically hidden.")
								.font(.footnote)
								.foregroundStyle(.secondary)
						}
						BuildTestNode(nodeListDensity: $nodeListDensity)
					}
				}
				Section(header: Text("Environment")) {
					VStack(alignment: .leading) {
						Toggle(isOn: $environmentEnableWeatherKit) {
							Label("Weather Conditions", systemImage: "cloud.sun")
							.labelStyle(.largeText)
						}
					}
				}
				Section(header: Text("App Data")) {
					Toggle(isOn: $purgeStaleNodes ) {
						Label {
							Text("Clear Stale Nodes")
						} icon: {
							Image(systemName: "list.bullet.circle")
						}
						.labelStyle(.largeText)
					}
					.onFirstAppear {
						purgeStaleNodes = purgeStaleNodeDays > 0
						Logger.services.info("ℹ️ Purge Stale Nodes toggle initialized to \(purgeStaleNodes)")
#if DEBUG
						showAutoConnect = true
#else
						if Bundle.main.isTestFlight {
							showAutoConnect = true
						}
#endif
					}
					.onChange(of: usageDataAndCrashReporting) { _, newUsageDataAndCrashReporting in
						if !newUsageDataAndCrashReporting {
							Datadog.set(trackingConsent: .notGranted)
						}
					}
					.onChange(of: purgeStaleNodes) { _, newValue in
						purgeStaleNodeDays = purgeStaleNodeDays > 0 ? purgeStaleNodeDays : 7
						purgeStaleNodeDays = newValue ? purgeStaleNodeDays : 0
						Logger.services.info("ℹ️ Purge Stale Nodes changed to \(purgeStaleNodeDays)")
					}

					.listRowSeparator(purgeStaleNodes ? .hidden : .visible)
					if purgeStaleNodes {
						VStack(alignment: .leading) {
							Text(String(localized: "After \(Int(purgeStaleNodeDays)) Days"))
							Slider(value: $purgeStaleNodeDays, in: 1...180, step: 1) {
							} minimumValueLabel: {
								Text("1")
							} maximumValueLabel: {
								Text("180")
							}
							.accessibilityLabel(String(localized: "Days before purging stale nodes", comment: "VoiceOver label for the purge stale nodes days slider"))
							.accessibilityValue(String(localized: "\(Int(purgeStaleNodeDays)) days", comment: "VoiceOver value announcing the number of days before purging stale nodes"))
						}
						Text("Favorited and ignored nodes are always retained. Other nodes are cleared from the app database on the schedule set by the user. (Nodes with PKC keys are always retained for at least 7 days.) This feature only purges nodes from the app that are not stored in the device node database.")
							.foregroundStyle(.secondary)
							.font(idiom == .phone ? .caption : .callout)
					}
					Button {
						isPresentingCoreDataResetConfirm = true
					} label: {
						Label {
							Text("Clear App Data")
						} icon: {
							Image(systemName: "trash")
								.foregroundStyle(Color.errorText)
						}
						.foregroundStyle(Color.errorText)
					}
					.hostedConfirmation(
						"Erase all app data?",
						isPresented: $isPresentingCoreDataResetConfirm,
						titleVisibility: .visible
					) {
						Button("Erase App Data", role: .destructive) {
							Task {
								try await accessoryManager.disconnect()
								
								/// Clear translation cache
								await TranslationCache.shared.clearAll()
								await DocTranslationService.shared.clearUIStringCache()
								
								/// Delete any node database backups too.
								for entry in NodeBackupManager.shared.listBackups() {
									_ = NodeBackupManager.shared.deleteBackup(forKey: entry.key)
								}
								await AccessoryManager.shared.clearDatabaseBehindResetGate(includeRoutes: true)
								clearNotifications()
								// Repopulate device catalog immediately — no reconnect happens after a full reset.
								try? await MeshtasticAPI.shared.refreshBundledDevicesData()
								// Images and msh.to links are network-backed, so they run in their own task
								// rather than blocking the reset from completing. `Task` rather than
								// `Task.detached` per the repo concurrency guideline; the pass handles its
								// own cancellation.
								Task(priority: .utility) {
									await MeshtasticAPI.shared.refreshDevicesPreferringAPI()
								}
							}
						}
					} message: {
						Text("This erases all nodes, messages, channels, waypoints, routes and logs in this app, plus your saved node backups, and disconnects your radio. Radio and app settings stay. This can't be undone.")
					}
					Button {
						isPresentingSettingsResetConfirm = true
					} label: {
						Label {
							Text("Reset App Settings")
						} icon: {
							Image(systemName: "arrow.counterclockwise.circle")
								.foregroundStyle(Color.errorText)
						}
						.foregroundStyle(Color.errorText)
					}
					.hostedConfirmation(
						"Reset app settings?",
						isPresented: $isPresentingSettingsResetConfirm,
						titleVisibility: .visible
					) {
						Button("Reset App Settings", role: .destructive) {
							UserDefaults.standard.reset()
						}
					} message: {
						Text("Notifications, map options and other preferences go back to their defaults. Your quick messages, hidden words, manual connections and preferred radio are cleared. Nodes and messages stay. This can't be undone.")
					}
				}
				Section(header: Text("Documentation Translations")) {
					Toggle(isOn: $participateInDistributedTranslations) {
						Label("Participate in Distributed Translations", systemImage: "globe")
						.labelStyle(.largeText)
					}
					Text("Upload on-device translated documentation to help improve translations for the community. Translated docs are shared anonymously so other users get instant translations without needing on-device models.")
						.foregroundStyle(.secondary)
						.font(idiom == .phone ? .caption : .callout)
				}
			}
			.labelStyle(.largeText)
		}
		.navigationTitle("App Settings")
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				ConnectedDevice(deviceConnected: accessoryManager.isConnected, name: accessoryManager.activeConnection?.device.shortName ?? "?")
			}
		}
	}
}

/// A sample row for the layout picked above. It uses the node list's own rows, so it always matches.
struct BuildTestNode: View {
	@Environment(\.modelContext) private var context
	@Binding var nodeListDensity: NodeListDensity
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@State private var previewNode: NodeInfoEntity?
	
	init(nodeListDensity: Binding<NodeListDensity>) {
		self._nodeListDensity = nodeListDensity
	}

	var body: some View {
		VStack {
			// Clearing the app data on this screen deletes the node.
			if let previewNode, previewNode.modelContext != nil, !previewNode.isDeleted {
				let connected = accessoryManager.activeDeviceNum ?? 0
				switch nodeListDensity {
				case .standard:
					NodeListItem(node: previewNode, isDirectlyConnected: previewNode.num == connected, connectedNode: connected)
				case .compact:
					NodeListItemCompact(node: previewNode, isDirectlyConnected: previewNode.num == connected, connectedNode: connected)
				}
			}
		}
		.task {
			loadPreviewNode()
		}
	}

	@MainActor
	private func loadPreviewNode() {
		var descriptor = FetchDescriptor<NodeInfoEntity>(
			sortBy: [SortDescriptor(\NodeInfoEntity.lastHeard, order: .reverse)]
		)
		descriptor.fetchLimit = 1
		guard let exampleNode = try? context.fetch(descriptor).first else {
			previewNode = nil
			return
		}
		previewNode = exampleNode
	}
}
