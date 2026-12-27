//
//  NodeActionWarnings.swift
//  Meshtastic
//

import SwiftUI

/// What powering a radio off means, for its confirmation.
struct PowerOffWarning: View {
	var body: some View {
		Text("It stops sending and receiving until someone turns it back on at the device.")
	}
}

/// What deleting a node means, for its confirmation.
struct DeleteNodeWarning: View {
	let isOnWidget: Bool

	var body: some View {
		// One Text: a dialog's message doesn't stack views.
		let warning = Text("This removes the node and its history from this app and from your radio. It comes back if your radio hears it again.")
		if isOnWidget {
			warning + Text(verbatim: " ") + Text(TrackedWidgetNodes.deleteWarning)
		} else {
			warning
		}
	}
}
