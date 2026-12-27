//
//  KeyMismatchRows.swift
//  Meshtastic
//

import OSLog
import SwiftUI

/// The rows under the key mismatch warning: both public keys, and when the node last restarted,
/// since a reset can explain a real key change.
struct KeyMismatchRows: View {
	let nodeNum: Int64
	let comparison: PublicKeyComparison
	let restart: NodeRestartEstimate

	/// Nodes already logged, so scrolling the row in and out doesn't repeat the entry.
	@MainActor private static var loggedNodes: Set<Int64> = []

	var body: some View {
		if comparison.keysMatch {
			Label {
				Text("Keys match: warning may be stale")
			} icon: {
				Image(systemName: "exclamationmark.triangle.fill")
					.foregroundStyle(.orange)
					.accessibilityHidden(true)
			}
			.onAppear {
				guard Self.loggedNodes.insert(nodeNum).inserted else { return }
				Logger.data.error("🐞 [Bug] Node \(nodeNum, privacy: .public) is flagged as a key mismatch, but its saved and new public keys are the same.")
			}
		}
		PublicKeyRow(title: "Saved key", copyLabel: "Copy saved key", key: comparison.saved)
		PublicKeyRow(title: "New key", copyLabel: "Copy new key", key: comparison.new)
		VStack(alignment: .leading, spacing: 6) {
			KeyDetailLine(title: "Uptime", value: uptimeText)
			if let reportedAt = restart.reportedAt {
				KeyDetailLine(title: "Uptime reported", value: reportedAt.formatted(date: .abbreviated, time: .shortened))
			}
			KeyDetailLine(
				title: "Last restart (estimated)",
				value: restart.lastRestart?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "Unknown")
			)
		}
	}

	private var uptimeText: String {
		guard let seconds = restart.uptimeSeconds else { return String(localized: "Not reported") }
		return Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
	}
}

private struct PublicKeyRow: View {
	let title: LocalizedStringKey
	let copyLabel: LocalizedStringKey
	let key: PublicKeySummary
	@State private var copied = false

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(title)
				.font(.headline)
			switch key.state {
			case .notStored:
				Text("Not stored")
					.foregroundStyle(Color.onSurfaceVariant)
			case .invalidLength:
				Text("Invalid length")
					.foregroundStyle(Color.errorText)
			case .valid:
				if let fingerprint = key.fingerprint {
					VStack(alignment: .leading, spacing: 2) {
						Text("Fingerprint")
							.font(.subheadline)
							.foregroundStyle(Color.onSurfaceVariant)
						Text(fingerprint)
							.font(.body.monospaced())
							.textSelection(.enabled)
					}
					.accessibilityElement(children: .combine)
				}
			}
			if let byteCount = key.byteCount {
				KeyDetailLine(title: "Key length", value: String(localized: "\(byteCount) bytes"))
				KeyDetailLine(
					title: "Received",
					value: key.receivedAt?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "Unknown")
				)
			}
			if let base64 = key.base64 {
				Button {
					UIPasteboard.general.string = base64
					copied = true
				} label: {
					Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
						.frame(minHeight: 44)
				}
				// Without a style of its own, a tap anywhere on the row presses the button.
				.buttonStyle(.borderless)
				.accessibilityLabel(copied ? "Copied" : copyLabel)
			}
		}
		// Otherwise the divider starts at the button's text instead of the row's edge.
		.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
		.onChange(of: key) { copied = false }
	}
}

/// A small name and value on one line, or on two when they don't fit.
private struct KeyDetailLine: View {
	let title: LocalizedStringKey
	let value: String

	var body: some View {
		ViewThatFits(in: .horizontal) {
			HStack {
				titleText
				Spacer()
				Text(value)
			}
			VStack(alignment: .leading, spacing: 2) {
				titleText
				Text(value)
			}
		}
		.font(.subheadline)
		.accessibilityElement(children: .combine)
	}

	private var titleText: some View {
		Text(title)
			.foregroundStyle(Color.onSurfaceVariant)
	}
}
