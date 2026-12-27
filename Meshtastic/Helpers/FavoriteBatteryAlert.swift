//
//  FavoriteBatteryAlert.swift
//  Meshtastic
//

import Foundation

/// Decides when a favorite node's battery reading is worth an alert: once when it drops to the
/// chosen level, then not again until it has clearly been charged.
enum FavoriteBatteryAlert {

	/// How far above the alert level a battery has to climb before it can alert again. Readings
	/// drift by a few percent, so rearming right at the level would alert over and over.
	static let rearmMargin = 10

	struct Outcome: Equatable {
		let notifies: Bool
		/// Whether the node has had its alert for this discharge.
		let isAlerted: Bool
	}

	/// - Parameters:
	///   - batteryLevel: The reported level. 0 means the node doesn't know it, and above 100
	///     means it runs on external power.
	///   - alertLevel: The level to alert at. 0 turns the alerts off.
	///   - isAlerted: Whether this discharge has already had its alert.
	static func evaluate(batteryLevel: Int, alertLevel: Int, isAlerted: Bool) -> Outcome {
		guard batteryLevel > 0, alertLevel > 0 else {
			return Outcome(notifies: false, isAlerted: isAlerted)
		}
		if batteryLevel <= alertLevel {
			return Outcome(notifies: !isAlerted, isAlerted: true)
		}
		return Outcome(notifies: false, isAlerted: isAlerted && batteryLevel < alertLevel + rearmMargin)
	}
}

extension MeshPackets {

	/// Alerts when a favorite node other than the connected radio is running low. Follows the
	/// Low Battery setting, and a muted node stays quiet.
	func notifyIfFavoriteBatteryLow(node: NodeInfoEntity, batteryLevel: Int32?) {
		guard UserDefaults.lowBatteryNotifications,
			  node.favorite,
			  !(node.user?.mute ?? false),
			  let batteryLevel else { return }

		let nodeNum = node.num
		var alertedNodes = Set(UserDefaults.favoriteBatteryAlertedNodes)
		let outcome = FavoriteBatteryAlert.evaluate(
			batteryLevel: Int(batteryLevel),
			alertLevel: UserDefaults.favoriteLowBatteryLevel,
			isAlerted: alertedNodes.contains(Int(nodeNum))
		)
		if outcome.isAlerted != alertedNodes.contains(Int(nodeNum)) {
			if outcome.isAlerted {
				alertedNodes.insert(Int(nodeNum))
			} else {
				alertedNodes.remove(Int(nodeNum))
			}
			// Saved, so relaunching the app doesn't repeat an alert.
			UserDefaults.favoriteBatteryAlertedNodes = alertedNodes.sorted()
		}
		guard outcome.notifies else { return }

		let name = node.user?.displayLongName ?? nodeNum.toHex()
		scheduleNotifications([
			Notification(
				id: "notification.lowbattery.\(nodeNum)",
				title: String(localized: "Low Battery", comment: "Notification title: a favorite node's battery is low"),
				subtitle: name,
				content: String(localized: "\(name) has \(Int(batteryLevel))% battery remaining.", comment: "Notification body: a favorite node's name and battery percentage"),
				target: "nodes",
				path: "meshtastic:///nodes?nodenum=\(nodeNum)"
			)
		])
	}
}
