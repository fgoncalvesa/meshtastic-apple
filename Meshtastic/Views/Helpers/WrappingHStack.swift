//
//  WrappingHStack.swift
//  Meshtastic
//

import SwiftUI

/// Lays its children out in a row and starts a new line when they no longer fit, so short facts
/// stay readable at large text sizes instead of truncating.
struct WrappingHStack: Layout {
	var spacing: CGFloat = 12
	var lineSpacing: CGFloat = 4

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		arrange(width: proposal.width ?? .infinity, subviews: subviews).size
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		let frames = arrange(width: bounds.width, subviews: subviews).frames
		for (subview, frame) in zip(subviews, frames) {
			subview.place(
				at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
				proposal: ProposedViewSize(frame.size)
			)
		}
	}

	private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
		var frames: [CGRect] = []
		var lineStart = 0
		var x: CGFloat = 0
		var y: CGFloat = 0
		var lineHeight: CGFloat = 0
		var usedWidth: CGFloat = 0

		// Children on one line share a vertical center.
		func finishLine() {
			for index in lineStart..<frames.count {
				frames[index].origin.y = y + (lineHeight - frames[index].height) / 2
			}
		}

		for subview in subviews {
			var size = subview.sizeThatFits(.unspecified)
			if size.width > width {
				size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
			}
			if x > 0, x + size.width > width {
				finishLine()
				lineStart = frames.count
				y += lineHeight + lineSpacing
				x = 0
				lineHeight = 0
			}
			frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
			usedWidth = max(usedWidth, x + size.width)
			x += size.width + spacing
			lineHeight = max(lineHeight, size.height)
		}
		finishLine()
		return (CGSize(width: usedWidth, height: y + lineHeight), frames)
	}
}
