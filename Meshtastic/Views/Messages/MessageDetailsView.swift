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
			ForEach(message.orderedAttempts) { attempt in
				Section(MessageDetails.attemptTitle(attempt)) {
					rows(MessageDetails.attemptRows(for: attempt, of: message))
				}
			}
			Section("What Happened") {
				if events.isEmpty {
					Text("There is no history for this message. The app keeps it for the last \(MessageSendLog.maximumMessages) messages sent from this version.")
						.foregroundStyle(Color.onSurfaceVariant)
				}
				ForEach(Array(events.enumerated()), id: \.offset) { _, event in
					VStack(alignment: .leading, spacing: 2) {
						Text(event.text(ownNode: message.fromUser?.num))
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
						status: status.text, explanation: explanation, events: events, ownNode: message.fromUser?.num,
						attempts: message.orderedAttempts.map {
							(title: MessageDetails.attemptTitle($0), rows: MessageDetails.attemptRows(for: $0, of: message))
						},
						rows: resultRows + signalRows + messageRows + conditionRows + radioRows)
					copied = true
				} label: {
					Label(copied ? "Copied" : "Copy Details", systemImage: copied ? "checkmark" : "doc.on.doc")
						.foregroundStyle(Color.accentColor)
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
				// A blank line keeps apart long relay names that wrap.
				LabeledContent(row.label, value: row.value.replacingOccurrences(of: "\n", with: "\n\n"))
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

	/// How the message ended, from the attempt that decided it.
	static func resultRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let attempt = message.decidingAttempt
		// Messages sent before attempts were stored still have their last error code and its time.
		let hasOldResult = attempt == nil && (message.receivedACK || message.ackError != 0)
		let code = attempt?.errorCode ?? (hasOldResult ? message.ackError : nil)
		let error = code.map { errorCode(Int($0)) }
		let resultAt = attempt?.resultAt
			?? (hasOldResult && message.ackTimestamp > 0 ? Date(timeIntervalSince1970: TimeInterval(message.ackTimestamp)) : nil)
		return [
			Row(
				label: String(localized: "Error Code"),
				value: code.flatMap { code in error.map { "\(code) (\($0.name))" } } ?? notReported,
				detail: code == 0 ? nil : error?.explanation),
			Row(label: String(localized: "Final Status Time"), value: time(resultAt)),
			Row(label: String(localized: "Reported By"), value: attempt.map { reporter(of: $0, context: context) } ?? notReported),
			Row(label: String(localized: "Time to Result"), value: seconds(attempt?.duration))
		]
	}

	/// One attempt at sending the message.
	static func attemptRows(for attempt: MessageAttemptEntity, of message: MessageEntity, now: Date = Date()) -> [Row] {
		[
			Row(label: String(localized: "Packet ID"), value: String(attempt.packetId ?? message.messageId)),
			Row(label: String(localized: "Started"), value: time(attempt.startedAt)),
			Row(label: String(localized: "Result"), value: outcome(attempt.outcome(isDirect: message.toUser != nil, now: now))),
			Row(label: String(localized: "Duration"), value: seconds(attempt.duration))
		]
	}

	static func attemptTitle(_ attempt: MessageAttemptEntity) -> String {
		String(localized: "Attempt \(Int(attempt.number))", comment: "Message details: %lld is 1 for the first time a message was sent")
	}

	static func outcome(_ outcome: AttemptOutcome) -> String {
		switch outcome {
		case .delivered: return String(localized: "Delivered", comment: "Message details: result of an attempt")
		case .relayed: return String(localized: "Repeated, not confirmed", comment: "Message details: result of an attempt")
		case .waiting: return String(localized: "Waiting", comment: "Message details: result of an attempt")
		case .failed(let code): return String(localized: "Failed: \(code) (\(errorCode(code).name))", comment: "Message details: result of an attempt, with the error number and name")
		case .notHandedOver: return String(localized: "Not handed to your radio", comment: "Message details: result of an attempt")
		case .noResult: return String(localized: "No result came back", comment: "Message details: result of an attempt")
		}
	}

	/// How the connected radio heard the packet that carried the result.
	static func signalRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let attempt = message.decidingAttempt
		let hasOldResult = attempt == nil && (message.receivedACK || message.ackError != 0)
		let snr = attempt?.snr ?? (hasOldResult && message.ackSNR != 0 ? message.ackSNR : nil)
		let relay = RelayByte(attempt?.relayByte.map(Int64.init) ?? (hasOldResult ? message.relayNode : 0))
		let ownNode = attempt?.connectedNode ?? message.fromUser?.num
		let relayNames = relay?.possibleNodes(in: context, except: ownNode).map { nodeName($0) }
		let possibleRelays = relayNames?.isEmpty == true
			? String(localized: "No known node matches", comment: "Message details: no node in the list ends in the relay's last byte")
			: relayNames?.joined(separator: "\n")
		return [
			Row(label: String(localized: "SNR"), value: snr.map { String(format: "%.2f dB", $0) } ?? notReported),
			Row(label: String(localized: "RSSI"), value: attempt?.rssi.map { "\($0) dBm" } ?? notReported),
			Row(label: String(localized: "Hops"), value: attempt?.hops.map { String($0) } ?? notReported),
			Row(label: String(localized: "Relay Node"), value: relay?.description ?? notReported),
			Row(label: String(localized: "Possible Relays"), value: possibleRelays ?? notReported)
		]
	}

	/// The connected radio's settings and latest readings when the message was sent.
	static func conditionRows(for message: MessageEntity, context: ModelContext) -> [Row] {
		let attempt = message.decidingAttempt
		let preset = attempt?.usesPreset == false
			? String(localized: "Custom", comment: "Message details: the radio used its own LoRa settings, not a preset")
			: attempt?.modemPreset.flatMap { ModemPresets(rawValue: Int($0))?.description }
		let battery = attempt?.batteryLevel.map { $0 > 100 ? "Plugged in".localized : "\($0)%" }
		var age: String?
		if let startedAt = attempt?.startedAt, let metricsTime = attempt?.metricsTime {
			// The radio's clock can be slightly ahead of the phone's.
			age = Duration.seconds(max(0, startedAt.timeIntervalSince(metricsTime)))
				.formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
		}
		var rows = [
			Row(label: String(localized: "Connected Node"), value: attempt?.connectedNode.map { nodeName($0, context: context) } ?? notReported),
			Row(label: String(localized: "Modem Preset"), value: preset ?? notReported),
			Row(label: String(localized: "Hop Limit When Sent"), value: attempt?.hopLimit.map { String($0) } ?? notReported),
			Row(label: String(localized: "Channel Utilization"), value: percent(attempt?.channelUtilization)),
			Row(label: String(localized: "Airtime"), value: percent(attempt?.airUtilTx)),
			Row(label: String(localized: "Battery"), value: battery ?? notReported),
			Row(label: String(localized: "Age of Readings"), value: age ?? notReported)
		]
		if let testLabel = attempt?.testLabel {
			rows.append(Row(label: String(localized: "Test Label"), value: testLabel))
		}
		return rows
	}

	private static func time(_ date: Date?) -> String {
		date?.formatted(date: .abbreviated, time: .standard) ?? notReported
	}

	private static func seconds(_ duration: TimeInterval?) -> String {
		duration.map {
			String(localized: "\($0.formatted(.number.precision(.fractionLength(1)))) seconds", comment: "Message details: time between sending and the result")
		} ?? notReported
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

	private static func reporter(of attempt: MessageAttemptEntity, context: ModelContext) -> String {
		guard let num = attempt.reporter, let isConnectedNode = attempt.reportedByConnectedNode else { return notReported }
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

	/// Plain text to paste into a bug report, with times in the phone's time zone. Leaves out the
	/// message text.
	static func report(
		status: String, explanation: String, events: [MessageSendEvent], ownNode: Int64?,
		attempts: [(title: String, rows: [Row])], rows: [Row]
	) -> String {
		var lines = [status, explanation, ""]
		lines += events.map { "\(time($0.date)) \($0.text(ownNode: ownNode))" }
		if !events.isEmpty { lines.append("") }
		for attempt in attempts {
			lines.append(attempt.title)
			lines += attempt.rows.map { "\($0.label): \($0.value)" }
			lines.append("")
		}
		lines += rows.map { row in "\(row.label): \(row.value)" + (row.detail.map { " - \($0)" } ?? "") }
		return lines.joined(separator: "\n")
	}
}
