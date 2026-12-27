import OSLog
import SwiftData
import SwiftUI

/// How many of the messages sent from this app were delivered, and why the others weren't.
struct DeliveryStatsView: View {
	@Environment(\.modelContext) private var context
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@AppStorage(SendConditions.testLabelKey) private var testLabel = ""
	@State private var records: [DeliveryRecord] = []
	@State private var period = DeliveryPeriod.today
	/// Nil shows every message.
	@State private var labelFilter: String?
	@State private var isExporting = false
	@State private var exportString = ""

	var body: some View {
		let shown = DeliveryStats.filter(records, period: period, testLabel: labelFilter)
		List {
			Section {
				Picker("Period", selection: $period) {
					ForEach(DeliveryPeriod.allCases) { Text($0.title).tag($0) }
				}
				.pickerStyle(.segmented)
				if !labels.isEmpty {
					Picker("Test Label", selection: $labelFilter) {
						Text("All Messages").tag(String?.none)
						ForEach(labels, id: \.self) { Text($0).tag(String?.some($0)) }
					}
				}
			}
			totals(DeliveryStats(shown))
			if !shown.isEmpty {
				Section("Channel and Direct") {
					breakdown(String(localized: "Channel messages"), shown.filter { !$0.isDirect })
					breakdown(String(localized: "Direct messages"), shown.filter(\.isDirect))
				}
				Section("Connected Node") {
					ForEach(nodes(in: shown), id: \.self) { node in
						breakdown(
							node.map { MessageDetails.nodeName($0, context: context) } ?? MessageDetails.notReported,
							shown.filter { $0.node == node })
					}
				}
			}
			failures(in: shown)
			Section {
				TextField("Test Label", text: $testLabel, prompt: Text("East window"))
					.autocorrectionDisabled()
					.submitLabel(.done)
			} header: {
				Text("Label New Messages")
			} footer: {
				Text("Optional. Saved with every message you send until you clear it, so you can compare places or antennas.")
			}
			Section {
				Button {
					exportString = DeliveryStats.csv(shown)
					isExporting = true
				} label: {
					Label("Export CSV", systemImage: "square.and.arrow.up")
				}
				.disabled(shown.isEmpty)
			} footer: {
				Text("Exports the messages counted above. The file has node IDs and your labels, but not the text of the messages.")
			}
		}
		.navigationTitle("Delivery Stats")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .topBarTrailing) {
				ConnectedDevice(deviceConnected: accessoryManager.isConnected, name: accessoryManager.activeConnection?.device.shortName ?? "?")
			}
		}
		.fileExporter(
			isPresented: $isExporting,
			document: CsvDocument(emptyCsv: exportString),
			contentType: .commaSeparatedText,
			defaultFilename: CsvDocument.exportFilename("\("Delivery Stats".localized) \(Date.now.exportTimestamp)"),
			onCompletion: { result in
				if case .failure(let error) = result {
					Logger.services.error("Delivery stats export failed: \(error.localizedDescription, privacy: .public)")
				}
			}
		)
		.task { reload() }
		.refreshable { reload() }
		.onReceive(NotificationCenter.default.publisher(for: .meshMessagesDidChange).receive(on: RunLoop.main)) { _ in reload() }
	}

	private var labels: [String] {
		Set(records.compactMap(\.conditions.testLabel)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
	}

	/// Busiest first.
	private func nodes(in records: [DeliveryRecord]) -> [Int64?] {
		Dictionary(grouping: records, by: \.node)
			.sorted { ($1.value.count, $0.key ?? .max) < ($0.value.count, $1.key ?? .max) }
			.map(\.key)
	}

	private func reload() {
		do {
			records = try DeliveryRecord.fetchAll(in: context)
		} catch {
			Logger.data.error("Could not load the delivery stats: \(error.localizedDescription, privacy: .public)")
		}
		// The last message with the chosen label may have been deleted.
		if let labelFilter, !labels.contains(labelFilter) { self.labelFilter = nil }
	}

	private func totals(_ stats: DeliveryStats) -> some View {
		Section {
			LabeledContent("Success Rate", value: Self.rate(stats))
				.font(.headline)
			LabeledContent("Sent", value: stats.sent.formatted())
			LabeledContent("Delivered", value: stats.delivered.formatted())
			LabeledContent("Failed", value: stats.failed.formatted())
			LabeledContent("Pending", value: stats.pending.formatted())
		} footer: {
			Text("The success rate leaves out pending messages. A direct message stays pending if a relay repeated it but the recipient never confirmed it. A message with no result after 5 minutes counts as failed.")
		}
	}

	private func breakdown(_ title: String, _ records: [DeliveryRecord]) -> some View {
		let stats = DeliveryStats(records)
		return VStack(alignment: .leading, spacing: 4) {
			LabeledContent(title, value: Self.rate(stats))
			Text("\(stats.sent) sent, \(stats.delivered) delivered, \(stats.failed) failed, \(stats.pending) pending")
				.font(.callout)
				.foregroundStyle(Color.onSurfaceVariant)
		}
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private func failures(in records: [DeliveryRecord]) -> some View {
		let failures = DeliveryStats.failures(in: records)
		if !failures.isEmpty {
			Section("Failures by Error Code") {
				ForEach(failures, id: \.code) { failure in
					VStack(alignment: .leading, spacing: 4) {
						if let code = failure.code {
							let error = MessageDetails.errorCode(code)
							LabeledContent("\(code) (\(error.name))", value: failure.count.formatted())
							Text(error.explanation)
								.font(.callout)
								.foregroundStyle(Color.onSurfaceVariant)
						} else {
							LabeledContent("No result came back", value: failure.count.formatted())
						}
					}
					.accessibilityElement(children: .combine)
				}
			}
		}
	}

	private static func rate(_ stats: DeliveryStats) -> String {
		stats.successRate?.formatted(.percent.precision(.fractionLength(0)))
			?? String(localized: "No results yet", comment: "Delivery stats: no message has been delivered or failed")
	}
}
