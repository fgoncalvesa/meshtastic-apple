//
//  AddRowButton.swift
//  Meshtastic
//

import SwiftUI

/// The Add button under a text field in an editable list. The colors are set on the label because
/// a list tints a label's icon itself, which left it blue while the button was disabled.
struct AddRowButton: View {
	@Environment(\.isEnabled) private var isEnabled
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Label {
				Text("Add")
			} icon: {
				Image(systemName: "plus")
					.foregroundStyle(color)
			}
			.foregroundStyle(color)
		}
	}

	private var color: Color {
		isEnabled ? .accentColor : Color(.tertiaryLabel)
	}
}
