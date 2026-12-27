import OSLog
import SwiftData
import SwiftUI

/// How many of the messages sent from this app were delivered, and why the others weren't.
struct DeliveryStatsView: View {
	@Environment(\.modelContext) private var context
	@EnvironmentObject private var accessoryManager: AccessoryManager
	@AppStorage(MessageAttemptEntity.testLabelKey) private var testLabel = ""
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
			totals(shown)
			if !shown.isEmpty {
				Section("Channel and Direct") {
					breakdown(String(localized: "Channel messages"), shown.filter { !$0.isDirect })
					breakdown(String(localized: "Direct messages"), shown.filter(\.isDirect))
				}
				Section("Connected Node") {
					ForEach(nodes(in: shown), id: \.self) { node in
						breakdown(
							node.map { MessageDetails.nodeName($0, context: context) } ?? MessageDetails.notReported,
							DeliveryStats.filter(shown) { $0.node == node })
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
				Text("Exports each attempt counted above, with times in UTC. The file has node IDs and your labels, but not the text of the messages.")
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
		Set(records.flatMap(\.attempts).compactMap(\.testLabel)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
	}

	/// Busiest first.
	private func nodes(in records: [DeliveryRecord]) -> [Int64?] {
		Dictionary(grouping: records.flatMap(\.attempts), by: \.node)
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

	@ViewBuilder
	private func totals(_ records: [DeliveryRecord]) -> some View {
		Section("Messages") {
			counts(DeliveryStats(messages: records))
		}
		Section {
			counts(DeliveryStats(attempts: records))
		} header: {
			Text("Attempts")
		} footer: {
			Text("Each time you tap Try Again is another attempt at the same message. A message is delivered once any attempt is. The success rates leave out pending ones. A direct message stays pending if a relay repeated it but the recipient never confirmed it. No result after 5 minutes counts as failed. Messages sent before the app kept attempts count as one.")
		}
	}

	@ViewBuilder
	private func counts(_ stats: DeliveryStats) -> some View {
		LabeledContent("Success Rate", value: Self.rate(stats))
			.font(.headline)
		LabeledContent("Delivered", value: Self.delivered(stats))
		LabeledContent("Failed", value: stats.failed.formatted())
		LabeledContent("Pending", value: stats.pending.formatted())
	}

	private func breakdown(_ title: String, _ records: [DeliveryRecord]) -> some View {
		let messages = DeliveryStats(messages: records)
		let attempts = DeliveryStats(attempts: records)
		return VStack(alignment: .leading, spacing: 4) {
			LabeledContent(title, value: Self.rate(messages))
			Text("Delivered \(Self.delivered(messages)) messages, \(Self.delivered(attempts)) attempts", comment: "Delivery stats: %@ is a count such as 1 of 2")
				.font(.callout)
				.foregroundStyle(Color.onSurfaceVariant)
		}
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private func failures(in records: [DeliveryRecord]) -> some View {
		let failures = DeliveryStats.failures(in: records)
		if !failures.isEmpty {
			Section("Failed Attempts by Error Code") {
				ForEach(failures, id: \.outcome) { failure in
					VStack(alignment: .leading, spacing: 4) {
						if case .failed(let code) = failure.outcome {
							let error = MessageDetails.errorCode(code)
							LabeledContent("\(code) (\(error.name))", value: failure.count.formatted())
							Text(error.explanation)
								.font(.callout)
								.foregroundStyle(Color.onSurfaceVariant)
						} else {
							LabeledContent(MessageDetails.outcome(failure.outcome), value: failure.count.formatted())
						}
					}
					.accessibilityElement(children: .combine)
				}
			}
		}
	}

	private static func delivered(_ stats: DeliveryStats) -> String {
		String(localized: "\(stats.delivered) of \(stats.sent)", comment: "Delivery stats: how many were delivered out of how many were sent")
	}

	private static func rate(_ stats: DeliveryStats) -> String {
		stats.successRate?.formatted(.percent.precision(.fractionLength(0)))
			?? String(localized: "No results yet", comment: "Delivery stats: no message has been delivered or failed")
	}
}
