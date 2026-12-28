//
//  TabReselectionDelegateTests.swift
//  MeshtasticTests
//

import Testing
import UIKit
@testable import Meshtastic

@Suite("Tapping the selected tab with unsaved changes")
@MainActor
struct TabReselectionDelegateTests {

	private final class OriginalDelegate: NSObject, UITabBarControllerDelegate {
		var asked: [UIViewController] = []
		var selected: [UIViewController] = []

		func tabBarController(_ controller: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
			asked.append(viewController)
			return true
		}

		func tabBarController(_ controller: UITabBarController, didSelect viewController: UIViewController) {
			selected.append(viewController)
		}
	}

	private let first = UIViewController()
	private let second = UIViewController()
	private let original = OriginalDelegate()
	private let tabs = UITabBarController()

	init() {
		tabs.viewControllers = [first, second]
		tabs.selectedViewController = first
		tabs.delegate = original
	}

	@Test func refusesTheSelectedTabAndAsks() {
		let proxy = TabReselectionDelegate()
		var asks = 0
		proxy.onReselect = { asks += 1 }
		proxy.attach(to: tabs)

		#expect(tabs.delegate?.tabBarController?(tabs, shouldSelect: first) == false)
		#expect(asks == 1)
		#expect(original.asked.isEmpty)
	}

	@Test func passesOtherTabsAndCallbacksOn() {
		let proxy = TabReselectionDelegate()
		var asks = 0
		proxy.onReselect = { asks += 1 }
		proxy.attach(to: tabs)

		#expect(tabs.delegate?.tabBarController?(tabs, shouldSelect: second) == true)
		tabs.delegate?.tabBarController?(tabs, didSelect: second)
		#expect(asks == 0)
		#expect(original.asked == [second])
		#expect(original.selected == [second])
	}

	@Test func handsTheDelegateBack() {
		let proxy = TabReselectionDelegate()
		proxy.attach(to: tabs)
		proxy.attach(to: tabs)
		#expect(tabs.delegate === proxy)
		proxy.detach()
		#expect(tabs.delegate === original)
	}
}
