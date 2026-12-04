import Foundation

enum DeviceKind: String, Codable, CaseIterable, Sendable {
    case desktop, laptop, phone, tablet, tv, printer, router, camera, nas, iot, unknown

    var label: String {
        switch self {
        case .desktop: String(localized: "Computer")
        case .laptop: String(localized: "Laptop")
        case .phone: String(localized: "Phone")
        case .tablet: String(localized: "Tablet")
        case .tv: String(localized: "TV / Media")
        case .printer: String(localized: "Printer")
        case .router: String(localized: "Router / Network")
        case .camera: String(localized: "Camera")
        case .nas: String(localized: "NAS / Server")
        case .iot: String(localized: "IoT / Smart Home")
        case .unknown: String(localized: "Unknown")
        }
    }
}

struct ServiceEntry: Codable, Hashable, Sendable, Identifiable {
    var port: UInt16
    var name: String
    var scheme: LinkScheme?
    var title: String?
    var server: String?

    var id: UInt16 { port }

    func url(host: String) -> URL? {
        scheme?.url(host: host, port: port, defaultPort: scheme?.defaultPort ?? 0)
    }

    var detail: String? {
        let parts = [title, server].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Everything learned about one host during a scan. Stored as JSON inside a saved scan.
struct DiscoveredDevice: Codable, Hashable, Sendable, Identifiable {
    var ip: UInt32
    var mac: String?
    var vendor: String?
    var kind: DeviceKind = .unknown
    var isOnline: Bool = true
    var isSelf: Bool = false
    var isGateway: Bool = false

    var mdnsName: String?
    var dnsName: String?
    var netbiosName: String?
    var workgroup: String?
    var upnpName: String?
    var upnpManufacturer: String?
    var upnpModel: String?
    var upnpDeviceType: String?
    var model: String?
    var bonjourServices: [BonjourService] = []
    var openPorts: [ServiceEntry] = []
    var ttl: Int?
    var rtt: Double?
    var sources: [String] = []
    var lastSeen: Date = Date()

    var id: UInt32 { ip }
    var ipString: String { IPv4.string(ip) }

    var macIsRandomized: Bool { mac.map(MAC.isRandomized) ?? false }

    /// Notes are keyed by MAC address when known so they follow the device across scans.
    var noteKey: String { mac ?? ipString }

    var displayName: String {
        if let name = [mdnsName, netbiosName, upnpName, bonjourServices.first(where: { $0.type == "_googlecast._tcp" })?.txt["fn"],
                       dnsName.map(Self.shortDNS)].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
            return name
        }
        return ""
    }

    var vendorDisplay: String {
        if let vendor, !vendor.isEmpty { return vendor }
        if let upnpManufacturer, !upnpManufacturer.isEmpty { return upnpManufacturer }
        if macIsRandomized { return String(localized: "Private address") }
        return ""
    }

    var webServices: [ServiceEntry] { openPorts.filter { $0.scheme?.isWeb == true } }

    static func shortDNS(_ name: String) -> String {
        var trimmed = name
        if trimmed.hasSuffix(".") { trimmed.removeLast() }
        // Drop common home-router suffixes like ".lan", ".home", ".local", ".fritz.box".
        for suffix in [".local", ".lan", ".home", ".localdomain", ".fritz.box", ".home.arpa", ".router", ".domain", ".modem"] where trimmed.lowercased().hasSuffix(suffix) {
            trimmed.removeLast(suffix.count)
            break
        }
        return trimmed
    }

    mutating func addSource(_ source: String) {
        if !sources.contains(source) { sources.append(source) }
    }
}
