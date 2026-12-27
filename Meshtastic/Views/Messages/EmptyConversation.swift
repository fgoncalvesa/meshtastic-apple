import SwiftUI

/// Shown in a conversation that has no messages.
struct EmptyConversation: View {
	let destination: MessageDestination

	var body: some View {
		ContentUnavailableView {
			Label("No Messages Yet", systemImage: "bubble.left.and.bubble.right")
		} description: {
			switch destination {
			case .user: Text("Messages you send here go to this person.")
			case .channel where destination.isArchived: EmptyView()
			case .channel: Text("Messages you send here go to everyone on this channel.")
			}
		}
	}
}
