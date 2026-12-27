//
//  NodeListControls.swift
//  Meshtastic
//

import SwiftUI

/// The line under the node search field: the sort order, the filters and help.
struct NodeListControls: View {
	@Binding var sort: NodeListSort
	@Binding var isEditingFilters: Bool
	@Binding var isShowingHelp: Bool
	@ObservedObject var filters: NodeFilterParameters

	var body: some View {
		HStack(alignment: .top, spacing: 8) {
			WrappingHStack(spacing: 8, lineSpacing: 0) {
				sortMenu
				filterButton
				if filters.isFiltering {
					resetButton
				}
			}
			Spacer(minLength: 0)
			helpButton
		}
		.buttonStyle(.plain)
		.padding(.horizontal)
	}

	private var sortMenu: some View {
		Menu {
			Picker("Sort By", selection: $sort) {
				ForEach(NodeListSort.allCases) { sort in
					Label(sort.title, systemImage: sort.systemImage).tag(sort)
				}
			}
		} label: {
			HStack(spacing: 6) {
				Image(systemName: "arrow.up.arrow.down")
					.imageScale(.small)
				Text(sort.title)
			}
			.chip()
		}
		.accessibilityLabel(String(localized: "Sort nodes", comment: "VoiceOver label for the node list sort menu"))
		.accessibilityValue(sort.title)
	}

	private var filterButton: some View {
		Button {
			withAnimation { isEditingFilters.toggle() }
		} label: {
			HStack(spacing: 6) {
				Image(systemName: "line.3.horizontal.decrease")
					.imageScale(.small)
				Text("Filter")
			}
			.chip(isActive: filters.isFiltering)
		}
		.accessibilityLabel(isEditingFilters ? String(localized: "Hide node filters", comment: "VoiceOver label for the node filter toggle button when filters are showing") : String(localized: "Show node filters", comment: "VoiceOver label for the node filter toggle button when filters are hidden"))
		.accessibilityAddTraits(filters.isFiltering ? .isSelected : [])
	}

	private var resetButton: some View {
		Button {
			withAnimation { filters.reset() }
		} label: {
			Text("Reset")
				.chip()
		}
		.accessibilityLabel(String(localized: "Reset node filters", comment: "VoiceOver label for the reset node filters button"))
		.accessibilityHint(String(localized: "Clears all active node filters.", comment: "VoiceOver hint for the reset node filters button"))
	}

	private var helpButton: some View {
		Button {
			withAnimation { isShowingHelp.toggle() }
		} label: {
			Image(systemName: isShowingHelp ? "questionmark.circle.fill" : "questionmark.circle")
				.font(.title3)
				.foregroundStyle(Color.accentColor)
				.frame(minWidth: 44, minHeight: 44, alignment: .trailing)
				.contentShape(Rectangle())
		}
		.accessibilityLabel(isShowingHelp ? String(localized: "Hide help", comment: "VoiceOver label for the help toggle button when help is showing") : String(localized: "Show help", comment: "VoiceOver label for the help toggle button when help is hidden"))
	}
}
