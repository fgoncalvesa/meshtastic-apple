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
		let radioRows = MessageDetails.radioRows(accessoryManager: accessoryManager, context: context)
		let explanation = status.canRetry ? MessageSendLog.explanation(for: events) ?? status.detail : status.detail
		return List {
			Section {
				VStack(alignment: .leading, spacing: 6) {
					Label(status.text, systemImage: status.systemImage)
						.font(.headline)
						.foregroundStyle(status.color)
					Text(explanation)
				}
				.accessibilityElement(children: .combine)
				if let onRetry {
					Button("Try Again") {
						dismiss()
						onRetry()
					}
				}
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
			Section("Radio Now") { rows(radioRows) }
			Section {
				Button {
					UIPasteboard.general.string = MessageDetails.report(
						status: status.text, explanation: explanation, events: events, rows: messageRows + radioRows)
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
			LabeledContent(row.label, value: row.value)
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
		if message.ackError != 0 {
			let name = RoutingError(rawValue: Int(message.ackError)).map { String(describing: $0) } ?? "?"
			rows.append(Row(label: String(localized: "Error Code"), value: "\(message.ackError) (\(name))"))
		}
		if message.ackTimestamp > 0 {
			let answered = Date(timeIntervalSince1970: TimeInterval(message.ackTimestamp))
			rows.append(Row(label: String(localized: "Last Answer"), value: answered.formatted(date: .abbreviated, time: .standard)))
		}
		if message.ackSNR != 0 {
			rows.append(Row(label: String(localized: "Answer SNR"), value: String(format: "%.2f dB", message.ackSNR)))
		}
		return rows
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
		lines += rows.map { "\($0.label): \($0.value)" }
		return lines.joined(separator: "\n")
	}
}
