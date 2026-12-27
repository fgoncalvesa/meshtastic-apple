import SwiftData
import SwiftUI

/// Everything the app knows about how a sent message went out, and why it may have failed.
struct MessageDetailsView: View {
	@Environment(\.dismiss) private var dismiss
	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager

	let message: MessageEntity
	let status: MessageDeliveryStatus
	/// Nil when the message can't be sent again.
	var onRetry: (() -> Void)?
	@State private var copied = false

	var body: some View {
		NavigationStack {
			// The message can be deleted while this is open, and reading a deleted one crashes.
			if message.modelContext != nil, !message.isDeleted {
				details
			} else {
				ContentUnavailableView("Message Deleted", systemImage: "trash")
			}
		}
		.presentationDetents([.medium, .large])
	}

	private var details: some View {
		let events = MessageSendLog.shared.events(for: message.messageId)
		let messageRows = MessageDetails.messageRows(for: message)
		let resultRows = MessageDetails.resultRows(for: message, context: context)
		let signalRows = MessageDetails.signalRows(for: message, context: context)
		let conditionRows = MessageDetails.conditionRows(for: message, context: context)
		let radioRows = MessageDetails.radioRows(accessoryManager: accessoryManager, context: context)
		let explanation = status.canRetry ? MessageSendLog.explanation(for: events) ?? status.detail : status.detail
		return List {
			Section {
				VStack(alignment: .leading, spacing: 6) {
					Label(status.text, systemImage: status.systemImage)
						.font(.headline)
						.foregroundStyle(status.color)
					// The error code below has the same text when that is all the app knows.
					if !resultRows.contains(where: { $0.detail == explanation }) {
						Text(explanation)
					}
				}
				.accessibilityElement(children: .combine)
				if let onRetry {
					Button("Try Again") {
						dismiss()
						onRetry()
					}
				}
			}
			Section("Final Status") { rows(resultRows) }
			Section {
				rows(signalRows)
			} header: {
				Text("Signal and Relay")
			} footer: {
				Text("How your radio heard the result. It may have heard it from a relay instead of the recipient. A relay is known only by the last two digits of its ID, so several nodes can match.")
			}
			Section("What Happened") {
				if events.isEmpty {
					Text("There is no history for this message. The app keeps it for the last \(MessageSendLog.maximumMessages) messages sent from this version.")
						.foregroundStyle(Color.onSurfaceVariant)
				}
				ForEach(Array(events.enumerated()), id: \.offset) { _, event in
					VStack(alignment: .leading, spacing: 2) {
						Text(event.text)
						Text(event.date.formatted(date: .abbreviated, time: .standard))
							.font(.caption)
							.foregroundStyle(Color.onSurfaceVariant)
					}
					.accessibilityElement(children: .combine)
				}
			}
			Section("Message") { rows(messageRows) }
			Section("When It Was Sent") { rows(conditionRows) }
			Section("Radio Now") { rows(radioRows) }
			Section {
				Button {
					UIPasteboard.general.string = MessageDetails.report(
						status: status.text, explanation: explanation, events: events, rows: resultRows + signalRows + messageRows + conditionRows + radioRows)
					copied = true
				} label: {
					Label(copied ? "Copied" : "Copy Details", systemImage: copied ? "checkmark" : "doc.on.doc")
				}
			} footer: {
				Text("The copy includes node IDs, but not the text of the message.")
			}
		}
		.navigationTitle("Delivery Details")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItem(placement: .confirmationAction) {
				Button("Done") { dismiss() }
			}
		}
	}

	private func rows(_ rows: [MessageDetails.Row]) -> some View {
		ForEach(rows) { row in
			VStack(alignment: .leading, spacing: 4) {
				LabeledContent(row.label, value: row.value)
				if let detail = row.detail {
					Text(detail)
						.font(.callout)
						.foregroundStyle(Color.onSurfaceVariant)
				}
			}
			.textSelection(.enabled)
		}
	}
}

/// The rows of the details screen, also used for the copied report.
enum MessageDetails {
	struct Row: Identifiable, Equatable {
		var id: String { label }
		let label: String
		let value: String
		/// Plain text shown under the row.
		var detail: String?
	}

	/// Stands in for anything the radio didn't send. Nothing here is worked out from other values.
	static var notReported: String {
		String(localized: "Not reported", comment: "Message details: the radio didn't send this value")
	}

	static func messageRows(for message: MessageEntity) -> [Row] {
		var rows = [
			Row(label: String(localized: "Message ID"), value: String(message.messageId)),
			Row(label: String(localized: "Sent"), value: message.timestamp.formatted(date: .abbreviated, time: .standard))
		]
		if let from = message.fromUser?.num {
			rows.append(Row(label: String(localized: "From"), value: from.toHex()))
		}
		if let toUser = message.toUser {
			rows.append(Row(label: String(localized: "To"), value: toUser.num.toHex()))
			rows.append(Row(
				label: String(localized: "Encryption"),
				value: message.pkiEncrypted
					? String(localized: "Recipient's key", comment: "Message details: how a direct message is encrypted")
					: String(localized: "Channel key", comment: "Message details: how a direct message is encrypted")))
		} else {
			rows.append(Row(label: String(localized: "Channel"), value: String(message.channel)))
		}
		return rows
	}

	/// How the latest attempt ended.
	static func resultRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let hasResult = message.hasResult
		let error = errorCode(Int(message.ackError))
		return [
			Row(
				label: String(localized: "Error Code"),
				value: hasResult ? "\(message.ackError) (\(error.name))" : notReported,
				detail: message.ackError == 0 ? nil : error.explanation),
			Row(
				label: String(localized: "Final Status Time"),
				value: hasResult && message.ackTimestamp > 0
					? Date(timeIntervalSince1970: TimeInterval(message.ackTimestamp)).formatted(date: .abbreviated, time: .standard)
					: notReported),
			Row(label: String(localized: "Reported By"), value: hasResult ? reporter(of: message, context: context) : notReported),
			Row(
				label: String(localized: "Time to Result"),
				value: (hasResult ? message.timeToResult : nil).map {
					String(localized: "\($0.formatted(.number.precision(.fractionLength(1)))) seconds", comment: "Message details: time between sending and the result")
				} ?? notReported)
		]
	}

	/// How the connected radio heard the packet that carried the result.
	static func signalRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let hasResult = message.hasResult
		let relay = hasResult ? RelayByte(message.relayNode) : nil
		let relayNames = relay?.possibleNodes(in: context).map { nodeName($0) }
		let possibleRelays = relayNames?.isEmpty == true
			? String(localized: "No known node matches", comment: "Message details: no node in the list ends in the relay's last byte")
			: relayNames?.joined(separator: "\n")
		return [
			Row(
				label: String(localized: "SNR"),
				value: hasResult && message.ackSNR != 0 ? String(format: "%.2f dB", message.ackSNR) : notReported),
			Row(label: String(localized: "RSSI"), value: (hasResult ? message.resultRSSI : nil).map { "\($0) dBm" } ?? notReported),
			Row(label: String(localized: "Hops"), value: (hasResult ? message.resultHops : nil).map { String($0) } ?? notReported),
			Row(label: String(localized: "Relay Node"), value: relay?.description ?? notReported),
			Row(label: String(localized: "Possible Relays"), value: possibleRelays ?? notReported)
		]
	}

	/// The connected radio's settings and latest readings when the message was sent.
	static func conditionRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let conditions = SendConditions(of: message)
		let preset = conditions.usesPreset == false
			? String(localized: "Custom", comment: "Message details: the radio used its own LoRa settings, not a preset")
			: conditions.modemPreset.flatMap { ModemPresets(rawValue: Int($0))?.description }
		let battery = conditions.batteryLevel.map { $0 > 100 ? "Plugged in".localized : "\($0)%" }
		var age: String?
		if let sentAt = conditions.sentAt, let metricsTime = conditions.metricsTime {
			// The radio's clock can be slightly ahead of the phone's.
			age = Duration.seconds(max(0, sentAt.timeIntervalSince(metricsTime)))
				.formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
		}
		var rows = [
			Row(label: String(localized: "Connected Node"), value: conditions.node.map { nodeName($0, context: context) } ?? notReported),
			Row(label: String(localized: "Modem Preset"), value: preset ?? notReported),
			Row(label: String(localized: "Hop Limit When Sent"), value: conditions.hopLimit.map { String($0) } ?? notReported),
			Row(label: String(localized: "Channel Utilization"), value: percent(conditions.channelUtilization)),
			Row(label: String(localized: "Airtime"), value: percent(conditions.airUtilTx)),
			Row(label: String(localized: "Battery"), value: battery ?? notReported),
			Row(label: String(localized: "Age of Readings"), value: age ?? notReported)
		]
		if let testLabel = conditions.testLabel {
			rows.append(Row(label: String(localized: "Test Label"), value: testLabel))
		}
		return rows
	}

	private static func percent(_ value: Float?) -> String {
		value.map { String(format: "%.2f%%", $0) } ?? notReported
	}

	/// The protobuf's name for a routing error, and what it means in plain words.
	static func errorCode(_ code: Int) -> (name: String, explanation: String) {
		guard let error = RoutingError(rawValue: code) else {
			return (
				String(localized: "unknown", comment: "Message details: a routing error code the app doesn't know"),
				String(localized: "This app doesn't know this error code. Newer radio firmware may have added it."))
		}
		return (String(describing: error.protoEnumValue()), error.description)
	}

	private static func reporter(of message: MessageEntity, context: ModelContext) -> String {
		guard let num = message.resultReporter, let isConnectedNode = message.resultFromConnectedNode else { return notReported }
		return isConnectedNode
			? String(localized: "This radio", comment: "Message details: the connected radio reported the result")
			: nodeName(num, context: context)
	}

	/// A node's name and ID, or only its ID when the name isn't known.
	static func nodeName(_ num: Int64, context: ModelContext) -> String {
		var descriptor = FetchDescriptor<UserEntity>(predicate: #Predicate { $0.num == num })
		descriptor.fetchLimit = 1
		return (try? context.fetch(descriptor))?.first.map { nodeName($0) } ?? num.toHex()
	}

	private static func nodeName(_ user: UserEntity) -> String {
		guard let name = user.localLongName, !name.isEmpty else { return user.num.toHex() }
		return "\(name) (\(user.num.toHex()))"
	}

	@MainActor
	static func radioRows(accessoryManager: AccessoryManager, context: ModelContext) -> [Row] {
		guard accessoryManager.isConnected, let device = accessoryManager.activeConnection?.device else {
			return [Row(label: String(localized: "Connection"), value: String(localized: "Not connected"))]
		}
		var rows = [Row(label: String(localized: "Connection"), value: device.transportType.displayName)]
		if let firmware = device.firmwareVersion {
			rows.append(Row(label: String(localized: "Firmware"), value: firmware))
		}
		guard let num = device.num, let lora = getNodeInfo(id: num, context: context)?.loRaConfig else { return rows }
		if let region = RegionCodes(rawValue: Int(lora.regionCode)) {
			rows.append(Row(label: String(localized: "Region"), value: region.description))
		}
		if lora.usePreset, let preset = ModemPresets(rawValue: Int(lora.modemPreset)) {
			rows.append(Row(label: String(localized: "Preset"), value: preset.description))
		}
		rows.append(Row(label: String(localized: "Hop Limit"), value: String(lora.hopLimit)))
		rows.append(Row(
			label: String(localized: "Transmit"),
			value: lora.txEnabled ? String(localized: "On") : String(localized: "Off")))
		return rows
	}

	/// Plain text to paste into a bug report. Leaves out the message text.
	static func report(status: String, explanation: String, events: [MessageSendEvent], rows: [Row]) -> String {
		var lines = [status, explanation, ""]
		lines += events.map { "\($0.date.formatted(.iso8601)) \($0.text)" }
		if !events.isEmpty { lines.append("") }
		lines += rows.map { row in "\(row.label): \(row.value)" + (row.detail.map { " - \($0)" } ?? "") }
		return lines.joined(separator: "\n")
	}
}
