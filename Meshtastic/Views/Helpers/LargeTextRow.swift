import SwiftUI

/// A label and its value on one line. At accessibility text sizes the value moves below the
/// label, so neither is squeezed into a narrow column.
struct DetailRow<Title: View, Value: View>: View {
	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
	@ScaledMetric(relativeTo: .body) private var iconWidth = LargeTextLabel.iconWidth
	var alignment: VerticalAlignment = .center
	@ViewBuilder let title: Title
	@ViewBuilder let value: Value

	var body: some View {
		if dynamicTypeSize.isAccessibilitySize {
			VStack(alignment: .leading, spacing: 4) {
				title
				value
					.multilineTextAlignment(.leading)
					// Lines up with the title, past the icon.
					.padding(.leading, iconWidth + LargeTextLabel.spacing)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		} else {
			HStack(alignment: alignment) {
				title
				Spacer()
				value
					.multilineTextAlignment(.trailing)
			}
		}
	}
}

/// The standard label, except at accessibility text sizes, where the system wraps a long title
/// under the icon. This keeps every line of the title beside it.
struct LargeTextLabelStyle: LabelStyle {
	func makeBody(configuration: Configuration) -> some View {
		LargeTextLabel(configuration: configuration)
	}
}

private struct LargeTextLabel: View {
	@Environment(\.dynamicTypeSize) private var dynamicTypeSize
	static let iconWidth: CGFloat = 26
	static let spacing: CGFloat = 12
	@ScaledMetric(relativeTo: .body) private var iconWidth = Self.iconWidth
	let configuration: LabelStyleConfiguration

	var body: some View {
		if dynamicTypeSize.isAccessibilitySize {
			HStack(alignment: .firstTextBaseline, spacing: Self.spacing) {
				configuration.icon
					.foregroundStyle(.tint)
					.frame(width: iconWidth)
				configuration.title
			}
		} else {
			Label(configuration)
		}
	}
}

extension LabelStyle where Self == LargeTextLabelStyle {
	static var largeText: LargeTextLabelStyle { LargeTextLabelStyle() }
}
