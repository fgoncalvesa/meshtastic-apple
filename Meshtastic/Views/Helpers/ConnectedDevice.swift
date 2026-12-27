/*
 Abstract:
 A view draws the indicator used in the upper right corner for views using BLE
 */

import SwiftUI

struct ConnectedDevice: View {

	let deviceConnected: Bool
	let name: String
	let mqttProxyConnected: Bool
	let mqttUplinkEnabled: Bool
	let mqttDownlinkEnabled: Bool
	let mqttTopic: String
	let phoneOnly: Bool
	let showActivityLights: Bool

	init(
		deviceConnected: Bool,
		name: String,
		mqttProxyConnected: Bool = false,
		mqttUplinkEnabled: Bool = false,
		mqttDownlinkEnabled: Bool = false,
		mqttTopic: String = "",
		phoneOnly: Bool = false,
		showActivityLights: Bool = true
	) {
		self.deviceConnected = deviceConnected
		self.name = name
		self.mqttProxyConnected = mqttProxyConnected
		self.mqttUplinkEnabled = mqttUplinkEnabled
		self.mqttDownlinkEnabled = mqttDownlinkEnabled
		self.mqttTopic = mqttTopic
		self.phoneOnly = phoneOnly
		self.showActivityLights = showActivityLights
	}

	var body: some View {
		// The bar doesn't always have room for everything: in landscape on the open iPhone Duo the
		// item gets a narrow slot. Drop the name, then the activity lights, rather than overflow it.
		ViewThatFits(in: .horizontal) {
			indicator(showName: true, showLights: showActivityLights)
			indicator(showName: false, showLights: showActivityLights)
			indicator(showName: false, showLights: false)
		}
		.if(.os26) { $0.padding(.leading, 5.0) }
	}

	/// The radio's name and whether it is connected.
	private var accessibilityStatus: String {
		deviceConnected
			? String(localized: "\(name.formatNodeNameForVoiceOver()), connected", comment: "VoiceOver label for the connected radio in the top bar. The value is its short name.")
			: String(localized: "No radio connected", comment: "VoiceOver label for the top bar when no radio is connected")
	}

	private func indicator(showName: Bool, showLights: Bool) -> some View {
		HStack {
			if showLights {
				RXTXIndicatorWidget()
					.accessibilityLabel(accessibilityStatus)
					.accessibilityHint(String(localized: "Shows packet counts", comment: "VoiceOver hint: opens the sent and received packet counts"))
			}
			if (phoneOnly && UIDevice.current.userInterfaceIdiom == .phone) || !phoneOnly {
				if deviceConnected {
					// Create an HStack for connected state with proper accessibility
					HStack {
						if mqttUplinkEnabled || mqttDownlinkEnabled {
							MQTTIcon(connected: mqttProxyConnected, uplink: mqttUplinkEnabled, downlink: mqttDownlinkEnabled, topic: mqttTopic)
								.accessibilityHidden(true)
						}
						Image(systemName: "link.circle.fill")
							.imageScale(.large)
							.foregroundColor(.green)
							.symbolRenderingMode(.hierarchical)
							.accessibilityHidden(true)
						if showName {
							Text(name.addingVariationSelectors)
								.font(name.isEmoji() ? .title : .callout)
								.foregroundColor(.gray)
								.lineLimit(1)
								.fixedSize()
								.accessibilityHidden(true)
						}
					}
					.accessibilityElement(children: .ignore)
					.accessibilityLabel(accessibilityStatus)
					// The activity lights already say it.
					.accessibilityHidden(showLights)
				} else {
					// Create a container for disconnected state
					HStack {
						Image("custom.link.slash")
							.imageScale(.medium)
							.foregroundColor(.red)
							.symbolRenderingMode(.hierarchical)
							.accessibilityHidden(true)
					}
					.accessibilityElement(children: .ignore)
					.accessibilityLabel(accessibilityStatus)
					.accessibilityHidden(showLights)
				}
			}
		}
		.fixedSize()
	}
}

#Preview("Multiple variants") {
	VStack(alignment: .trailing) {
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: true, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: true, mqttDownlinkEnabled: true, mqttTopic: "msh/US/2/e/#")
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: true, mqttDownlinkEnabled: false)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: true, mqttDownlinkEnabled: false)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false, mqttUplinkEnabled: false, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true, mqttUplinkEnabled: false, mqttDownlinkEnabled: true)
		ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: true)
		ConnectedDevice(deviceConnected: false, name: "MEMO", mqttProxyConnected: false)
	}
	.environmentObject(AccessoryManager.shared)
}

#Preview("Navigation header item") {
	NavigationView {
		Text("Connect screen")
			.navigationTitle("Connect")
			.toolbar {
				ToolbarItem(placement: .topBarLeading) {
					MeshtasticLogo()
				}
				ToolbarItem(placement: .topBarTrailing) {
					ConnectedDevice(deviceConnected: true, name: "MEMO", mqttProxyConnected: false)
						.environmentObject(AccessoryManager.shared)
				}
			}
	}
}
