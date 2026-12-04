import Foundation
import SwiftData

/// A saved scan. Devices are stored as a JSON blob so the schema stays simple and fast.
@Model
final class ScanRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var date: Date
    var targets: String
    var modeRaw: String
    var duration: Double
    var deviceCount: Int
    var onlineCount: Int
    @Attribute(.externalStorage) var devicesData: Data

    init(name: String, targets: String, mode: ScanMode, duration: Double, devices: [DiscoveredDevice]) {
        self.id = UUID()
        self.name = name
        self.date = Date()
        self.targets = targets
        self.modeRaw = mode.rawValue
        self.duration = duration
        self.deviceCount = devices.count
        self.onlineCount = devices.filter(\.isOnline).count
        self.devicesData = (try? JSONEncoder().encode(devices)) ?? Data()
    }

    var mode: ScanMode { ScanMode(rawValue: modeRaw) ?? .normal }

    func decodeDevices() -> [DiscoveredDevice] {
        (try? JSONDecoder().decode([DiscoveredDevice].self, from: devicesData)) ?? []
    }

    func store(_ devices: [DiscoveredDevice]) {
        devicesData = (try? JSONEncoder().encode(devices)) ?? Data()
        deviceCount = devices.count
        onlineCount = devices.filter(\.isOnline).count
    }
}

/// User note attached to a device (keyed by MAC, or IP when the MAC is unknown).
@Model
final class DeviceNote {
    @Attribute(.unique) var key: String
    var text: String
    var updatedAt: Date

    init(key: String, text: String) {
        self.key = key
        self.text = text
        self.updatedAt = Date()
    }
}
