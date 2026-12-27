import SwiftUI
import OSLog

/// The delivery status under a sent message. A message that didn't arrive also gets a visible
/// Try Again. Tapping the status, or the message itself, opens its details.
struct MessageDeliveryFooter: View {
	@EnvironmentObject var accessoryManager: AccessoryManager

	let message: MessageEntity
	let destination: MessageDestination
	let status: MessageDeliveryStatus
	var onMessageSent: (() -> Void)?
	/// Also set by a tap on the message.
	@Binding var isShowingDetails: Bool
	@State private var isShowingRetryFailure = false
	@State private var retryFailure = ""

	/// The status still shows in an archived conversation, but there is nowhere to send it.
	private var canRetry: Bool {
		status.canRetry && !destination.isArchived
	}

	var body: some View {
		statusRow
			.hostedSheet(isPresented: $isShowingDetails) {
				MessageDetailsView(message: message, status: status, onRetry: canRetry ? retryMessage : nil)
					.environmentObject(accessoryManager)
			}
			.hostedAlert("Message Not Sent", isPresented: $isShowingRetryFailure) {
				Button("OK", role: .cancel) {}
			} message: {
				Text(retryFailure)
			}
	}

	@ViewBuilder private var statusRow: some View {
		if status.canRetry {
			WrappingHStack(spacing: 12, lineSpacing: 0) {
				Button {
					isShowingDetails = true
				} label: {
					MessageDeliveryStatusLabel(status: status)
						.frame(minHeight: 44)
						.contentShape(Rectangle())
				}
				.accessibilityHint(String(localized: "Shows why, and what happened", comment: "VoiceOver hint: opens the details of a message that wasn't delivered"))
				if canRetry {
					Button(action: retryMessage) {
						Text("Try Again")
							.font(.footnote.weight(.semibold))
							.foregroundStyle(Color.accentColor)
							.frame(minWidth: 44, minHeight: 44)
							.contentShape(Rectangle())
					}
				}
			}
			.buttonStyle(.plain)
		} else {
			MessageDeliveryStatusLabel(status: status)
				.onTapGesture { isShowingDetails = true }
		}
	}

	/// Sends the same message again rather than replacing it.
	///
	/// This used to delete the message and send a new one, which gave it a new id and a new
	/// timestamp: the row disappeared from the conversation and a different one appeared at the
	/// bottom. A send that threw left nothing behind at all, so the text was gone.
	private func retryMessage() {
		guard canRetry else { return }
		guard accessoryManager.isConnected else {
			showRetryFailure(MessageSendFailure.notConnected)
			return
		}
		let messageID = message.messageId
		let message = self.message
		Task {
			do {
				try await accessoryManager.resendMessage(message)
				if case .channel = destination {
					await MainActor.run { onMessageSent?() }
				}
			} catch {
				// The message keeps its row and its failed status, so there is something to
				// try again on rather than a hole in the conversation.
				Logger.services.warning("Failed to resend message \(messageID, privacy: .public): \(error.localizedDescription, privacy: .public)")
				showRetryFailure(MessageSendFailure.text(isConnected: accessoryManager.isConnected))
			}
		}
	}

	private func showRetryFailure(_ text: String) {
		retryFailure = text
		// The details sheet may still be closing, and an alert can't open until it has.
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { isShowingRetryFailure = true }
	}
}

/// What to tell someone when a message can't be handed to the radio.
enum MessageSendFailure {
	static var notConnected: String {
		String(localized: "No radio is connected. Connect to your radio, then try again.")
	}

	static func text(isConnected: Bool) -> String {
		isConnected ? String(localized: "The message couldn't be handed to your radio. Try again.") : notConnected
	}
}

extension View {
	/// Opens a sent message's details when it is tapped. Links in the message still open.
	@ViewBuilder func opensMessageDetails(_ enabled: Bool, isPresented: Binding<Bool>) -> some View {
		if enabled {
			onTapGesture { isPresented.wrappedValue = true }
				.accessibilityAction(named: Text("Delivery Details")) { isPresented.wrappedValue = true }
		} else {
			self
		}
	}
}
