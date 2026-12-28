// MARK: Color+Brand
//
//  Color+Brand.swift
//  Meshtastic
//
//  Offgrid Chat color tokens, taken from the app icon: blue #3B5BDB, deep blue #25348F,
//  sky #A9B8FF and amber #FFB224. Status colors follow the Meshtastic design standards.
//
//  System color shadows (.primary, .secondary) ensure every existing
//  call-site picks up the branded palette with no per-file changes.

import SwiftUI

// MARK: - System Color Shadows

extension Color {

	/// Branded accent — shadows SwiftUI `Color.accentColor`. The `AccentColor` asset: blue
	/// #3B5BDB light / sky #A9B8FF dark.
	///
	/// This is the accent for text and glyphs, and it is the app-wide tint, so plain buttons,
	/// toolbar items, links and tab labels all use it. Blue on a dark surface is under 4.5:1,
	/// so dark mode needs the light blue.
	static var accentColor: Color { Color("AccentColor") }

	/// The accent as a fill under white text: prominent buttons, message bubbles, badges.
	/// Blue #3B5BDB in both modes, because white on sky is about 1.9:1.
	static let accentFill = Color("Colors/MeshtasticAccent")

	/// Amber #FFB224 in both modes, only for things that want attention, such as unread counts.
	/// Text on it is `onAmber`; white would be about 1.8:1.
	static let amber = Color("Colors/MeshtasticAmber")
	static let onAmber = Color(red: 0x2B / 255, green: 0x1C / 255, blue: 0)

	/// Branded primary text — shadows SwiftUI `Color.primary`
	/// #1A2145 light / #ECEFFC dark
	static let primary = Color("Colors/MeshtasticPrimary")

	/// Branded secondary — shadows SwiftUI `Color.secondary`
	/// #545B80 light / #B9C0E2 dark
	static let secondary = Color("Colors/MeshtasticSecondary")

	/// On-surface variant for descriptive/secondary text (timestamps, previews)
	/// #545B80 light / #B9C0E2 dark — WCAG AA compliant
	static let onSurfaceVariant = Color("Colors/MeshtasticOnSurfaceVariant")

	/// Branded success green — shadows SwiftUI `Color.green`
	/// Green 600 #3FB86D light / Green 500 #67EA94 dark
	static let green = Color("Colors/MeshtasticSuccess")

	/// Branded warning amber — shadows SwiftUI `Color.orange`
	/// Warning #E8A33E both modes
	static let orange = Color("Colors/MeshtasticWarning")

	/// Branded error red — shadows SwiftUI `Color.red`
	/// Error #E05252 both modes
	static let red = Color("Colors/MeshtasticError")

	/// Status colors for text. The brand warning, success and error colors are for icons and
	/// fills: as text on a light background they are 2.2:1, 2.5:1 and 3.8:1. These are at least
	/// 4.5:1 on every list and sheet background in both modes.
	static let warningText = Color("Colors/MeshtasticWarningText")
	static let successText = Color("Colors/MeshtasticSuccessText")
	static let errorText = Color("Colors/MeshtasticErrorText")

	/// Branded blue — shadows SwiftUI `Color.blue`
	/// #3B5BDB light / #7C93F5 dark
	static let blue = Color("Colors/MeshtasticInfo")

	/// Hardware rung colors, one per rung, shared by the section heading and the item's mark
	/// (meshtastic/design#160). Declared rather than derived from the accent, which event
	/// editions re-tint.
	/// Supported: #137136 light / #67EA94 dark.
	static let tierSupported = Color("Colors/MeshtasticTierSupported")
	/// Maker: sky #075985 light / #7DD3FC dark.
	static let tierMaker = Color("Colors/MeshtasticTierMaker")
	/// Community: #A16207 light / #E8A33E dark.
	static let tierCommunity = Color("Colors/MeshtasticTierCommunity")

	/// Message search/jump highlight wash — amber #FFB224 with baked
	/// per-mode alpha (0.25 light / 0.32 dark) so it composites to a warm cream
	/// on light lists and a readable gold on dark, instead of the muddy olive
	/// that translucent system yellow produced over black.
	static let messageHighlight = Color("Colors/MeshtasticHighlight")
}
