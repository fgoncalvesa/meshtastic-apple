//
//  FindRadioRow.swift
//  Meshtastic
//

import SwiftUI

/// Shown in the list of radios while none has been found: whether the app is looking, and what
/// to do to make a radio appear.
struct FindRadioRow: View {
	let isSearching: Bool

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			if isSearching {
				HStack(spacing: 10) {
					ProgressView()
					Text("Searching for radios…")
						.font(.headline)
				}
				.accessibilityElement(children: .combine)
			}
			step(1, "Turn your radio on.")
			step(2, "Keep it close to this device.")
			step(3, "Tap it here when it appears.")
		}
		.padding(.vertical, 8)
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 10) {
			Text(verbatim: "\(number).")
				.monospacedDigit()
				.foregroundStyle(Color.onSurfaceVariant)
			Text(text)
				.foregroundStyle(Color.primary)
				.fixedSize(horizontal: false, vertical: true)
		}
		.font(.callout)
		.accessibilityElement(children: .combine)
	}
}
