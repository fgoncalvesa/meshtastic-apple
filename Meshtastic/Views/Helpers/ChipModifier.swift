//
//  ChipModifier.swift
//  Meshtastic
//

import SwiftUI

/// A small rounded button in the incoming bubble's colors, or filled with the accent when active.
/// It draws 32 points tall but takes taps over 44.
private struct ChipModifier: ViewModifier {
	let isActive: Bool

	func body(content: Content) -> some View {
		content
			.font(.subheadline)
			.lineLimit(1)
			.foregroundStyle(isActive ? Color.white : Color("Colors/MeshtasticBubbleText"))
			.padding(.horizontal, 12)
			.padding(.vertical, 6)
			.frame(minHeight: 32)
			.background(isActive ? Color.accentFill : Color("Colors/MeshtasticBubble"), in: Capsule())
			.frame(minHeight: 44)
			.contentShape(Rectangle())
	}
}

extension View {
	func chip(isActive: Bool = false) -> some View {
		modifier(ChipModifier(isActive: isActive))
	}
}
