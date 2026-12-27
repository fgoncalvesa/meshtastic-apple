//
//  UserList.swift
//  Meshtastic
//
//  Copyright(c) Garth Vander Houwen 8/29/23.
//

import SwiftUI
@preconcurrency import SwiftData
import OSLog
import TipKit

struct UserList: View {

	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager
	@State private var editingFilters = false
	@State private var showingHelp = false
	@State private var showingTrustConfirm: Bool = false
	@EnvironmentObject private var filters: NodeFilterParameters
	@Binding var node: NodeInfoEntity?
	@Binding var userSelection: UserEntity?

	var body: some View {
		VStack {
			FilteredUserList(withFilters: filters, node: $node, userSelection: $userSelection)
			.hostedSheet(isPresented: $editingFilters) {
				NodeListFilter(filterTitle: "Contact Filters", showsEncryptedFilter: false, filters: filters)
			}
			.hostedSheet(isPresented: $showingHelp) {
				DirectMessagesHelp()
			}
			.safeAreaInset(edge: .bottom, alignment: .leading) {
				HStack {
					Button(action: {
						withAnimation {
							showingHelp = !showingHelp
						}
					}) {
						Image(systemName: !editingFilters ? "questionmark.circle" : "questionmark.circle.fill")
							.padding(.vertical, 5)
					}
					.tint(Color(UIColor.secondarySystemBackground))
					.foregroundColor(.accentColor)
					.buttonStyle(.borderedProminent)
					.accessibilityLabel(showingHelp ? String(localized: "Hide help", comment: "VoiceOver label for the help toggle button when help is showing") : String(localized: "Show help", comment: "VoiceOver label for the help toggle button when help is hidden"))
					Spacer()
					if filters.isFiltering {
						Button(action: {
							withAnimation {
								filters.reset()
							}
						}) {
							Image(systemName: "arrow.counterclockwise.circle")
								.padding(.vertical, 5)
						}
						.tint(Color(UIColor.secondarySystemBackground))
						.foregroundColor(.accentColor)
						.buttonStyle(.borderedProminent)
						.accessibilityLabel(String(localized: "Reset contact filters", comment: "VoiceOver label for the reset contact filters button"))
						.accessibilityHint(String(localized: "Clears all active contact filters.", comment: "VoiceOver hint for the reset contact filters button"))
					}
					Button(action: {
						withAnimation {
							editingFilters = !editingFilters
						}
					}) {
						Image(systemName: filters.isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
							.padding(.vertical, 5)
					}
					.tint(Color(UIColor.secondarySystemBackground))
					.foregroundColor(.accentColor)
					.buttonStyle(.borderedProminent)
					.accessibilityLabel(editingFilters ? String(localized: "Hide contact filters", comment: "VoiceOver label for the contact filter toggle button when filters are showing") : String(localized: "Show contact filters", comment: "VoiceOver label for the contact filter toggle button when filters are hidden"))
				}
				.controlSize(.regular)
				.padding(5)
			}
			.padding(.bottom, 5)
			.searchable(text: $filters.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a contact")
			.autocorrectionDisabled(true)
			.dismissesKeyboardOnScroll()
		}
	}
}

private struct FilteredUserList: View {
	@EnvironmentObject var accessoryManager: AccessoryManager
	@EnvironmentObject var appState: AppState
	@Environment(\.modelContext) private var context

	@Query(sort: [SortDescriptor(\UserEntity.lastMessage, order: .reverse),
				  SortDescriptor(\UserEntity.longName)])
	private var allUsers: [UserEntity]
	@Binding var userSelection: UserEntity?
	@Binding var node: NodeInfoEntity?

	@State private var isPresentingDeleteUserMessagesConfirm: Bool = false
	@State private var userToDeleteMessages: UserEntity?
	@State private var directMessageSummaries: [Int64: DirectMessageSummary] = [:]
	/// Observed here too: the parent passes the same object each time, so SwiftUI wouldn't redraw
	/// this list when a filter changes.
	@ObservedObject private var filters: NodeFilterParameters

	init(withFilters: NodeFilterParameters, node: Binding<NodeInfoEntity?>, userSelection: Binding<UserEntity?>) {
		self.filters = withFilters
		self._node = node
		self._userSelection = userSelection
	}

	private var users: [UserEntity] {
		let searchText = filters.searchText.lowercased()
		let onlineThreshold = filters.isOnline ? Date().addingTimeInterval(-7_200) : nil
		let distanceBounds = filters.currentPreciseDistanceBounds
		let filterLookup = UserListFilterLookup(
			users: allUsers,
			distanceBounds: filters.distanceFilter ? distanceBounds : nil,
			context: context
		)
		let filtered = allUsers.filter {
			filters.matches(
				user: $0,
				normalizedSearchText: searchText,
				onlineThreshold: onlineThreshold,
				distanceBounds: distanceBounds,
				lookup: filterLookup
			)
		}
		// The query breaks ties by the broadcast long name; with display names set, break them by
		// the name each row shows instead.
		guard NodeDisplayNameStore.hasDisplayNames else { return filtered }
		return filtered.sorted { lhs, rhs in
			let lhsLastMessage = lhs.lastMessage ?? .distantPast
			let rhsLastMessage = rhs.lastMessage ?? .distantPast
			if lhsLastMessage != rhsLastMessage {
				return lhsLastMessage > rhsLastMessage
			}
			return lhs.displayLongName.localizedStandardCompare(rhs.displayLongName) == .orderedAscending
		}
	}

	var body: some View {
		let activeDeviceNum = Int64(accessoryManager.activeDeviceNum ?? 0)
		let containerGeneration = PersistenceController.shared.containerGeneration
		let visibleUsers = users.filter { $0.num != activeDeviceNum }
		let summaryUsers = allUsers.filter { $0.num != activeDeviceNum && $0.lastMessage != nil }
		let summaryUserNums = Set(summaryUsers.map(\.num))
		let summaryRefreshID = DirectMessageSummaryRefreshID(
			usersKey: directMessageSummaryRefreshKey(for: summaryUsers),
			unreadCount: appState.unreadDirectMessages,
			activeDeviceNum: activeDeviceNum,
			containerGeneration: containerGeneration
		)

		List(visibleUsers, selection: $userSelection) { user in
			DirectMessageUserRow(
				user: user,
				node: node,
				summary: directMessageSummaries[user.num],
				isPresentingDeleteUserMessagesConfirm: $isPresentingDeleteUserMessagesConfirm,
				userToDeleteMessages: $userToDeleteMessages
			)
		}
		.listStyle(.plain)
		.overlay {
			if visibleUsers.isEmpty { noMatches }
		}
		.hostedConfirmation(
			"This conversation will be deleted.",
			isPresented: $isPresentingDeleteUserMessagesConfirm,
			titleVisibility: .visible
		) {
			Button(role: .destructive) {
				Task {
					if let userToDelete = userToDeleteMessages {
						await MeshPackets.shared.deleteUserMessages(userNum: userToDelete.num)
						await MainActor.run {
							userToDeleteMessages = nil
						}
					}
				}
			} label: {
				Text("Delete")
			}
		}
		.navigationTitle(String.localizedStringWithFormat("Direct Messages (%@)".localized, String(visibleUsers.count)))
		.task(id: summaryRefreshID) {
			await refreshDirectMessageSummaries(
				for: summaryUserNums,
				containerGeneration: containerGeneration
			)
		}
	}

	/// Shown when the search or the filters leave nobody in the list. The filters are shared with the
	/// Nodes screen, so they can be on without having been set here.
	@ViewBuilder
	private var noMatches: some View {
		if filters.isFiltering || !filters.searchText.isEmpty {
			ContentUnavailableView {
				Label("No Matching Contacts", systemImage: "magnifyingglass")
			} description: {
				Text(filters.isFiltering
					? "Your filters may be hiding conversations. Nodes and Direct Messages share the same filters."
					: "Check the spelling or try another name.")
			} actions: {
				Group {
					if filters.isFiltering {
						// This clears the search too.
						Button("Clear Filters") { withAnimation { filters.reset() } }
					} else {
						Button("Clear Search") { filters.searchText = "" }
					}
				}
				.buttonStyle(.bordered)
				.controlSize(.large)
			}
		}
	}

	private func directMessageSummaryRefreshKey(for users: [UserEntity]) -> Int64 {
		var key = Int64(users.count)
		for user in users {
			key = key &* 31 &+ user.num
			if let lastMessage = user.lastMessage {
				key = key &* 31 &+ Int64(lastMessage.timeIntervalSince1970)
			}
		}
		return key
	}

	@MainActor
	private func refreshDirectMessageSummaries(
		for userNums: Set<Int64>,
		containerGeneration: Int
	) async {
		guard containerGeneration == PersistenceController.shared.containerGeneration else { return }
		guard !userNums.isEmpty else {
			directMessageSummaries = [:]
			return
		}

		do {
			// Coalesce a burst of refresh triggers; a newer one cancels this task during the wait.
			try await Task.sleep(for: .milliseconds(100))
			guard containerGeneration == PersistenceController.shared.containerGeneration else { return }
			let currentContainer = PersistenceController.shared.container
			guard context.container === currentContainer else { return }
			// Built per refresh: it costs little next to the fetch, and nothing has to track the
			// container it was made for.
			let actor = DirectMessageSummaryActor(modelContainer: currentContainer)
			let summaries = try await actor.summaries(for: userNums)
			guard !Task.isCancelled,
				  containerGeneration == PersistenceController.shared.containerGeneration else { return }
			directMessageSummaries = summaries
		} catch is CancellationError {
			return
		} catch {
			Logger.data.error("Failed to load direct message summaries: \(error.localizedDescription, privacy: .public)")
		}
	}
}

private struct DirectMessageUserRow: View {
	@Environment(\.modelContext) private var context
	@EnvironmentObject var accessoryManager: AccessoryManager

	@Bindable var user: UserEntity
	let node: NodeInfoEntity?
	let summary: DirectMessageSummary?
	@Binding var isPresentingDeleteUserMessagesConfirm: Bool
	@Binding var userToDeleteMessages: UserEntity?

	private var hasMessages: Bool { summary != nil }
	private var unreadCount: Int { summary?.unreadCount ?? 0 }

	var body: some View {
		NavigationLink(value: user) {
			ConversationRow(
				title: user.displayLongName,
				date: summary.map { Date(timeIntervalSince1970: TimeInterval($0.timestamp)) },
				preview: summary?.payload,
				unreadCount: unreadCount,
				unreadLabel: String(localized: "\(unreadCount) unread", comment: "VoiceOver: number of unread direct messages from this contact")
			) {
				CircleText(text: user.shortName ?? "?", color: Color(UIColor(hex: UInt32(user.num))))
			} accessories: {
				if user.pkiEncrypted {
					if !user.keyMatch {
						Image(systemName: "key.slash")
							.foregroundColor(.red)
							.accessibilityLabel(String(localized: "Encryption key mismatch", comment: "VoiceOver label for a contact whose public key no longer matches"))
					} else {
						Image(systemName: "lock.fill")
							.foregroundColor(.green)
							.accessibilityLabel(String(localized: "Encrypted", comment: "VoiceOver label for an encrypted contact"))
					}
				} else {
					Image(systemName: "lock.open.fill")
						.foregroundColor(.yellow)
						.accessibilityLabel(String(localized: "Not encrypted", comment: "VoiceOver label for an unencrypted contact"))
				}
				if user.userNode?.favorite ?? false {
					Image(systemName: "star.fill")
						.foregroundColor(.yellow)
						.accessibilityLabel(String(localized: "Favorite", comment: "VoiceOver label for a favorited contact"))
				}
			}
		}
		.accessibilityElement(children: .combine)
		.frame(minHeight: 62)
		.alignmentGuide(.listRowSeparatorLeading) {
			$0[.leading]
		}
		.contextMenu {
			Button {
				guard let userNode = user.userNode, let node else { return }
				let setToFavorite = !userNode.favorite
				Task {
					do {
						if setToFavorite {
							try await accessoryManager.setFavoriteNode(node: userNode, connectedNodeNum: Int64(node.num))
						} else {
							try await accessoryManager.removeFavoriteNode(node: userNode, connectedNodeNum: Int64(node.num))
						}
					} catch {
						Logger.mesh.error("Unable to change the favorite on the radio: \(error.localizedDescription, privacy: .public)")
						return
					}
					// Only once the radio has it, so the star never shows a change that wasn't made.
					userNode.favorite = setToFavorite
					do {
						try context.save()
					} catch {
						Logger.data.error("Save Node Favorite Error")
					}
				}
			} label: {
				Label((user.userNode?.favorite ?? false) ? "Un-Favorite" : "Favorite", systemImage: (user.userNode?.favorite ?? false) ? "star.slash.fill" : "star.fill")
			}
			Button {
				user.mute = !user.mute
				do {
					try context.save()
				} catch {
					Logger.data.error("Save User Mute Error")
				}
			} label: {
				Label(user.mute ? "Show Alerts" : "Hide Alerts", systemImage: user.mute ? "bell" : "bell.slash")
			}
			if hasMessages {
				Button(role: .destructive) {
					isPresentingDeleteUserMessagesConfirm = true
					userToDeleteMessages = user
				} label: {
					Label("Delete Messages", systemImage: "trash")
				}
			}
		}
	}
}

private struct UserListFilterLookup {
	private let distanceNodeNums: Set<Int64>?

	init(users: [UserEntity], distanceBounds: NodeDistanceFilterBounds?, context: ModelContext) {
		guard let distanceBounds else {
			self.distanceNodeNums = nil
			return
		}
		let nodeNums = Array(Set(users.map(\.num)))
		self.distanceNodeNums = Self.fetchDistanceNodeNums(nodeNums: nodeNums, bounds: distanceBounds, context: context)
	}

	func isWithinDistance(_ user: UserEntity) -> Bool {
		distanceNodeNums?.contains(user.num) ?? false
	}

	private static func fetchDistanceNodeNums(
		nodeNums: [Int64],
		bounds: NodeDistanceFilterBounds,
		context: ModelContext
	) -> Set<Int64> {
		guard !nodeNums.isEmpty else { return [] }
		let descriptor = FetchDescriptor<PositionEntity>(
			predicate: #Predicate<PositionEntity> {
				$0.latest == true
				&& $0.nodePosition != nil
				&& ($0.nodePosition.flatMap { nodeNums.contains($0.num) } ?? false)
			}
		)
		let positions = (try? context.fetch(descriptor)) ?? []
		return Set(positions.compactMap { position in
			guard bounds.contains(position) else { return nil }
			return position.nodePosition?.num
		})
	}
}

fileprivate extension NodeFilterParameters {
	/// In-memory filter matching for use with @Query results
	func matches(
		user: UserEntity,
		normalizedSearchText: String,
		onlineThreshold: Date?,
		distanceBounds: NodeDistanceFilterBounds?,
		lookup: UserListFilterLookup
	) -> Bool {
		// Search text
		if !normalizedSearchText.isEmpty {
			let matchesSearch = [user.userId, user.numString, user.hwModel, user.hwDisplayName, user.longName, user.localLongName, user.shortName]
				.compactMap { $0?.lowercased() }
				.contains { $0.contains(normalizedSearchText) }
			if !matchesSearch { return false }
		}
		// Mqtt and lora
		if !(viaLora && viaMqtt) {
			if viaLora {
				if user.userNode?.viaMqtt == true { return false }
			} else {
				if user.userNode?.viaMqtt != true { return false }
			}
		}
		// Roles
		if roleFilter && !deviceRoles.isEmpty {
			let userRole = Int(user.role)
			if !deviceRoles.contains(userRole) { return false }
		}
		// Hops Away
		if hopsAway == 0 {
			if user.userNode?.hopsAway != 0 { return false }
		} else if hopsAway > -1 {
			let nodeHops = user.userNode?.hopsAway ?? 0
			if nodeHops <= 0 || nodeHops > Int32(hopsAway) { return false }
		}
		// Online
		if isOnline {
			guard let lastHeard = user.userNode?.lastHeard,
				  let onlineThreshold else {
				return false
			}
			if lastHeard < onlineThreshold { return false }
		}
		if hidesUnheardOnCurrentLora && user.userNode?.isUnheardOnCurrentLora == true { return false }
		// Favorites
		if isFavorite {
			if user.userNode?.favorite != true { return false }
		}
		// Distance — only apply when we have a valid, precise phone GPS fix
		if distanceFilter, distanceBounds != nil {
			guard lookup.isWithinDistance(user) else {
				return false
			}
		}
		// Contacts we cannot direct message: the node says it is unmessagable, or we hold no public
		// key and the radio would refuse to send. Keep any that already have a thread so existing
		// conversations stay reachable.
		if !user.showsDirectMessageAction { return false }
		// Ignored
		if user.userNode?.ignored == true { return false }
		// Connected node
		if user.numString == String(UserDefaults.preferredPeripheralNum) { return false }
		return true
	}
}
