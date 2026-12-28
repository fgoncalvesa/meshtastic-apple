//
//  UnsavedChanges.swift
//  Meshtastic
//

import SwiftUI

extension View {
	/// Asks before the back button leaves a settings page whose edits haven't been sent to the radio.
	///
	/// The system back button can't be intercepted, so while there are unsaved changes it is swapped
	/// for one that asks first. Hiding it also turns off the swipe back. Tapping the tab already
	/// showing, which would go back to its first screen, asks too. Closing the page from code, as a
	/// finished save does, is not affected.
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
			.background(TabReselectionInterceptor(isActive: hasUnsavedChanges) { isAsking = true })
			.discardChangesAlert(isPresented: $isAsking) { dismiss() }
	}
}

/// Hears about a tap on the tab already showing before UIKit acts on it.
///
/// UIKit takes the tab back to its first screen by itself on such a tap, whatever the `TabView`
/// selection binding does, and only the tab bar controller's delegate can refuse. SwiftUI owns that
/// delegate, so while `isActive` a stand-in sits in front of it and passes everything else on.
private struct TabReselectionInterceptor: UIViewControllerRepresentable {
	let isActive: Bool
	let onReselect: () -> Void

	func makeUIViewController(context: Context) -> Controller { Controller() }

	func updateUIViewController(_ controller: Controller, context: Context) {
		controller.delegateProxy.onReselect = onReselect
		controller.isActive = isActive
	}

	static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
		controller.isActive = false
	}

	final class Controller: UIViewController {
		let delegateProxy = TabReselectionDelegate()
		var isActive = false {
			didSet { update() }
		}

		override func viewDidLoad() {
			super.viewDidLoad()
			view.isUserInteractionEnabled = false
			view.isAccessibilityElement = false
		}

		override func didMove(toParent parent: UIViewController?) {
			super.didMove(toParent: parent)
			update()
		}

		override func viewDidAppear(_ animated: Bool) {
			super.viewDidAppear(animated)
			update()
		}

		override func viewDidDisappear(_ animated: Bool) {
			super.viewDidDisappear(animated)
			delegateProxy.detach()
		}

		private func update() {
			if isActive, let tabBarController {
				delegateProxy.attach(to: tabBarController)
			} else {
				delegateProxy.detach()
			}
		}
	}
}

/// Stands in front of a tab bar controller's delegate and refuses a tap on the selected tab.
final class TabReselectionDelegate: NSObject, UITabBarControllerDelegate {
	var onReselect: () -> Void = {}
	private weak var original: UITabBarControllerDelegate?
	private weak var tabBarController: UITabBarController?

	func attach(to controller: UITabBarController) {
		guard controller.delegate !== self else { return }
		detach()
		original = controller.delegate
		tabBarController = controller
		controller.delegate = self
	}

	func detach() {
		if let tabBarController, tabBarController.delegate === self {
			tabBarController.delegate = original
		}
		tabBarController = nil
		original = nil
	}

	@available(iOS 18.0, macCatalyst 18.0, visionOS 2.0, *)
	func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
		if tab === tabBarController.selectedTab {
			onReselect()
			return false
		}
		if let answer = original?.tabBarController?(tabBarController, shouldSelectTab: tab) { return answer }
		guard let viewController = tab.viewController else { return true }
		return original?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
	}

	func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
		if viewController === tabBarController.selectedViewController {
			onReselect()
			return false
		}
		return original?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
	}

	// Everything not handled here goes straight to SwiftUI's own delegate.
	override func responds(to selector: Selector!) -> Bool {
		super.responds(to: selector) || original?.responds(to: selector) == true
	}

	override func forwardingTarget(for selector: Selector!) -> Any? {
		original?.responds(to: selector) == true ? original : super.forwardingTarget(for: selector)
	}
}
