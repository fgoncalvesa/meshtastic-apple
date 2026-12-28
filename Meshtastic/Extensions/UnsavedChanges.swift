//
//  UnsavedChanges.swift
//  Meshtastic
//

import SwiftUI

extension View {
	/// Asks before the back button leaves a settings page whose edits haven't been sent to the radio.
	///
	/// The system back button can't be intercepted, so while there are unsaved changes it is swapped
	/// for one that asks first. Hiding it also turns off the swipe back. Closing the page from code,
	/// as a finished save does, is not affected.
	func confirmsLeavingUnsaved(_ hasUnsavedChanges: Bool) -> some View {
		modifier(ConfirmLeavingUnsaved(hasUnsavedChanges: hasUnsavedChanges))
	}

	/// The question itself, for screens such as sheets that close themselves.
	func discardChangesAlert(isPresented: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
		hostedAlert(
			String(localized: "Discard your changes?", comment: "Title of the alert shown when leaving a settings page with unsaved edits"),
			isPresented: isPresented
		) {
			Button(String(localized: "Discard", comment: "Leave a settings page without saving the edits"), role: .destructive, action: onDiscard)
			Button(String(localized: "Keep Editing", comment: "Stay on a settings page with unsaved edits"), role: .cancel) { }
		} message: {
			Text("You haven't saved your changes to the radio yet.", comment: "Message of the alert shown when leaving a settings page with unsaved edits")
		}
	}
}

private struct ConfirmLeavingUnsaved: ViewModifier {
	let hasUnsavedChanges: Bool
	@Environment(\.dismiss) private var dismiss
	@State private var isAsking = false

	func body(content: Content) -> some View {
		content
			.navigationBarBackButtonHidden(hasUnsavedChanges)
			.toolbar {
				if hasUnsavedChanges {
					ToolbarItem(placement: .topBarLeading) {
						Button {
							isAsking = true
						} label: {
							Image(systemName: "chevron.backward")
						}
						.accessibilityLabel(String(localized: "Back", comment: "VoiceOver label for the back button"))
					}
				}
			}
			.discardChangesAlert(isPresented: $isAsking) { dismiss() }
	}
}
