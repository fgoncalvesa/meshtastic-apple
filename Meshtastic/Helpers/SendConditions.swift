import Foundation
import SwiftData

/// The connected radio's settings and latest readings when a message was sent. Anything the radio
/// hasn't reported stays nil.
struct SendConditions: Equatable {
	var sentAt: Date?
	var node: Int64?
	var hopLimit: Int32?
	var usesPreset: Bool?
	var modemPreset: Int32?
	var metricsTime: Date?
	var channelUtilization: Float?
	var airUtilTx: Float?
	var batteryLevel: Int32?
	var testLabel: String?

	/// Where the label typed in Delivery Stats is kept until it is cleared.
	static let testLabelKey = "deliveryTestLabel"

	/// - Parameter packetHopLimit: The hop limit the app put on the packet. 0 leaves it to the radio,
	///   which uses its own setting.
	init(node num: Int64, packetHopLimit: UInt32, context: ModelContext, defaults: UserDefaults = .standard, at date: Date = Date()) {
		sentAt = date
		node = num
		var descriptor = FetchDescriptor<NodeInfoEntity>(predicate: #Predicate { $0.num == num })
		descriptor.fetchLimit = 1
		let radio = (try? context.fetch(descriptor))?.first
		let lora = radio?.loRaConfig
		let limit = packetHopLimit > 0 ? Int32(truncatingIfNeeded: packetHopLimit) : lora?.hopLimit ?? 0
		hopLimit = limit > 0 ? limit : nil
		usesPreset = lora?.usePreset
		modemPreset = usesPreset == true ? lora?.modemPreset : nil
		// Readings that came with the node list have no time and can hold zeros the radio never sent.
		if let metrics = radio?.latestDeviceMetrics, let time = metrics.time {
			metricsTime = time
			channelUtilization = metrics.channelUtilization
			airUtilTx = metrics.airUtilTx
			batteryLevel = metrics.batteryLevel
		}
		let label = defaults.string(forKey: Self.testLabelKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		testLabel = label.isEmpty ? nil : label
	}

	/// The conditions already stored on a message.
	init(of message: MessageEntity) {
		sentAt = message.sentAt
		node = message.sentFromNode
		hopLimit = message.sentHopLimit
		usesPreset = message.sentWithPreset
		modemPreset = message.sentModemPreset
		metricsTime = message.sentMetricsTime
		channelUtilization = message.sentChannelUtilization
		airUtilTx = message.sentAirUtilTx
		batteryLevel = message.sentBatteryLevel
		testLabel = message.testLabel
	}

	func store(on message: MessageEntity) {
		message.sentAt = sentAt
		message.sentFromNode = node
		message.sentHopLimit = hopLimit
		message.sentWithPreset = usesPreset
		message.sentModemPreset = modemPreset
		message.sentMetricsTime = metricsTime
		message.sentChannelUtilization = channelUtilization
		message.sentAirUtilTx = airUtilTx
		message.sentBatteryLevel = batteryLevel
		message.testLabel = testLabel
	}
}
