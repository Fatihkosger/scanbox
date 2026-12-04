import Foundation
import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

enum SidebarItem: Hashable {
    case live
    case record(UUID)
}

enum StatusFilter: String, CaseIterable, Identifiable {
    case all, online, offline
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: String(localized: "All")
        case .online: String(localized: "Online")
        case .offline: String(localized: "Offline")
        }
    }
}

enum ScanStyle: String, CaseIterable, Identifiable {
    case normal, advanced
    var id: String { rawValue }
    var label: String {
        switch self {
        case .normal: String(localized: "Normal")
        case .advanced: String(localized: "Advanced")
        }
    }
}

@MainActor
@Observable
final class AppModel {
    // Input
    var targetText: String {
        didSet { UserDefaults.standard.set(targetText, forKey: "lastTarget") }
    }
    var scanStyle: ScanStyle = .normal
    var advancedMode: ScanMode = .customPorts
    var portText: String {
        didSet { UserDefaults.standard.set(portText, forKey: "lastPorts") }
    }
    var recentTargets: [String]

    // Live scan state
    var isScanning = false
    var phase: ScanPhase = .finished
    var fraction: Double = 0
    var liveDevices: [DiscoveredDevice] = []
    var liveAliveCount = 0
    var liveTitle: String?
    var localNetworkBlocked = false

    // Browsing
    var sidebarSelection: SidebarItem? = .live
    var selectedDeviceIDs: Set<UInt32> = []
    var showInspector = true
    var searchText = ""
    var statusFilter: StatusFilter = .all
    var sortOrder: [KeyPathComparator<DiscoveredDevice>] = [KeyPathComparator(\DiscoveredDevice.ip)]
    var toast: String?

    // Notes keyed by MAC/IP
    private(set) var notes: [String: String] = [:]

    @ObservationIgnored private var engine: ScanEngine?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var recordCache: [UUID: [DiscoveredDevice]] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored var modelContext: ModelContext?

    init() {
        let defaults = UserDefaults.standard
        targetText = defaults.string(forKey: "lastTarget") ?? NetworkInfo.suggestedTarget() ?? "192.168.1.1-254"
        portText = defaults.string(forKey: "lastPorts") ?? "21,22,80,443,554,3389,8000-8100"
        recentTargets = defaults.stringArray(forKey: "recentTargets") ?? []
    }

    func attach(_ context: ModelContext) {
        guard modelContext == nil else { return }
        modelContext = context
        let all = (try? context.fetch(FetchDescriptor<DeviceNote>())) ?? []
        notes = Dictionary(all.map { ($0.key, $0.text) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Validation

    @ObservationIgnored private var cachedValidation: (text: String, result: Result<TargetParser.Result, Error>)?

    var targetValidation: Result<TargetParser.Result, Error> {
        if let cachedValidation, cachedValidation.text == targetText { return cachedValidation.result }
        let result: Result<TargetParser.Result, Error> = Result { try TargetParser.parse(targetText) }
        cachedValidation = (targetText, result)
        return result
    }

    var portValidation: Result<[UInt16], Error> {
        Result { try PortSpecParser.parse(portText) }
    }

    var effectiveMode: ScanMode { scanStyle == .normal ? .normal : advancedMode }

    var canStart: Bool {
        guard !isScanning, case .success = targetValidation else { return false }
        if effectiveMode == .customPorts, case .failure = portValidation { return false }
        return true
    }

    // MARK: - Displayed devices

    var currentDevices: [DiscoveredDevice] {
        switch sidebarSelection {
        case .record(let id): return devices(for: id)
        default: return liveDevices
        }
    }

    var filteredDevices: [DiscoveredDevice] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        return currentDevices.filter { device in
            switch statusFilter {
            case .online where !device.isOnline: return false
            case .offline where device.isOnline: return false
            default: break
            }
            guard !query.isEmpty else { return true }
            let haystack = [device.displayName, device.ipString, device.vendorDisplay, device.mac ?? "", device.kind.label,
                            notes[device.noteKey] ?? "", device.model ?? "",
                            device.openPorts.map { "\($0.port) \($0.name)" }.joined(separator: " ")]
                .joined(separator: " ").lowercased()
            return haystack.contains(query)
        }
        .sorted(using: sortOrder)
    }

    var selectedDevice: DiscoveredDevice? {
        guard selectedDeviceIDs.count == 1, let id = selectedDeviceIDs.first else { return nil }
        return currentDevices.first { $0.id == id }
    }

    func devices(for id: UUID) -> [DiscoveredDevice] {
        if let cached = recordCache[id] { return cached }
        guard let context = modelContext,
              let record = try? context.fetch(FetchDescriptor<ScanRecord>(predicate: #Predicate { $0.id == id })).first else { return [] }
        let decoded = record.decodeDevices()
        recordCache[id] = decoded
        return decoded
    }

    func selectRecord(_ record: ScanRecord) {
        guard !isScanning else { return }
        targetText = record.targets
    }

    // MARK: - Scanning

    func startScan() {
        guard canStart, case .success(let parsed) = targetValidation else { return }
        var options = ScanOptions(mode: effectiveMode)
        if options.mode == .customPorts, case .success(let ports) = portValidation { options.customPorts = ports }
        options.portTimeout = UserDefaults.standard.object(forKey: "portTimeout") as? Double ?? 0.9

        let normalizedTargets = parsed.groups.joined(separator: ", ")
        rememberTarget(normalizedTargets)
        let engine = ScanEngine(targets: parsed.addresses, options: options)
        self.engine = engine
        isScanning = true
        phase = .preparing
        fraction = 0
        liveDevices = []
        liveAliveCount = 0
        liveTitle = normalizedTargets
        localNetworkBlocked = false
        sidebarSelection = .live
        selectedDeviceIDs = []
        let started = Date()
        let targetSet = Set(parsed.addresses)

        scanTask = Task { [weak self] in
            var last: ScanSnapshot?
            for await snapshot in engine.run() {
                guard let self else { return }
                last = snapshot
                self.apply(snapshot)
            }
            guard let self, let last else { return }
            let merged = self.mergeOffline(last.devices, targets: normalizedTargets, targetSet: targetSet)
            self.liveDevices = merged
            self.isScanning = false
            self.engine = nil
            if last.phase == .finished || !merged.isEmpty {
                self.saveScan(devices: merged, targets: normalizedTargets, mode: options.mode, duration: Date().timeIntervalSince(started))
            }
        }
    }

    func stopScan() {
        engine?.stop()
    }

    private func apply(_ snapshot: ScanSnapshot) {
        phase = snapshot.phase
        fraction = snapshot.fraction
        liveDevices = snapshot.devices
        liveAliveCount = snapshot.aliveCount
        localNetworkBlocked = snapshot.localNetworkBlocked
    }

    /// Adds devices from the previous scan of the same targets that did not answer this time, marked offline.
    private func mergeOffline(_ devices: [DiscoveredDevice], targets: String, targetSet: Set<UInt32>) -> [DiscoveredDevice] {
        guard let context = modelContext else { return devices }
        var descriptor = FetchDescriptor<ScanRecord>(predicate: #Predicate { $0.targets == targets },
                                                     sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let previous = try? context.fetch(descriptor).first else { return devices }
        var result = devices
        let onlineMACs = Set(devices.compactMap { $0.isOnline ? $0.mac : nil })
        var byIP = Dictionary(result.enumerated().map { ($1.ip, $0) }, uniquingKeysWith: { a, _ in a })
        for old in previous.decodeDevices() where targetSet.contains(old.ip) {
            if let mac = old.mac, onlineMACs.contains(mac) { continue }
            if let index = byIP[old.ip] {
                // Keep the richer info from the previous scan for devices that are offline now.
                if !result[index].isOnline && result[index].mac == old.mac {
                    var merged = old
                    merged.isOnline = false
                    result[index] = merged
                }
                continue
            }
            var offline = old
            offline.isOnline = false
            byIP[old.ip] = result.count
            result.append(offline)
        }
        return result.sorted { $0.ip < $1.ip }
    }

    private func saveScan(devices: [DiscoveredDevice], targets: String, mode: ScanMode, duration: Double) {
        guard let context = modelContext else { return }
        let record = ScanRecord(name: targets, targets: targets, mode: mode, duration: duration, devices: devices)
        context.insert(record)
        try? context.save()
        recordCache[record.id] = devices
        sidebarSelection = .record(record.id)
    }

    private func rememberTarget(_ target: String) {
        recentTargets.removeAll { $0 == target }
        recentTargets.insert(target, at: 0)
        recentTargets = Array(recentTargets.prefix(10))
        UserDefaults.standard.set(recentTargets, forKey: "recentTargets")
    }

    func deleteRecord(_ record: ScanRecord) {
        guard let context = modelContext else { return }
        if sidebarSelection == .record(record.id) { sidebarSelection = .live; liveDevices = [] ; liveTitle = nil }
        recordCache[record.id] = nil
        context.delete(record)
        try? context.save()
    }

    // MARK: - Notes

    func note(for device: DiscoveredDevice) -> String { notes[device.noteKey] ?? "" }

    func setNote(_ text: String, for device: DiscoveredDevice) {
        let key = device.noteKey
        guard notes[key, default: ""] != text else { return }
        notes[key] = text
        guard let context = modelContext else { return }
        let existing = try? context.fetch(FetchDescriptor<DeviceNote>(predicate: #Predicate { $0.key == key })).first
        if let existing {
            if text.isEmpty { context.delete(existing) } else { existing.text = text; existing.updatedAt = Date() }
        } else if !text.isEmpty {
            context.insert(DeviceNote(key: key, text: text))
        }
        try? context.save()
    }

    // MARK: - Actions

    func open(_ service: ServiceEntry, on device: DiscoveredDevice) {
        guard let url = service.url(host: device.ipString) else {
            copy("\(device.ipString):\(service.port)")
            return
        }
        if service.scheme == .rdp {
            openRDP(host: device.ipString, port: service.port)
            return
        }
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else {
            copy(url.absoluteString)
        }
    }

    /// Remote Desktop clients (Windows App / Microsoft Remote Desktop) open `.rdp` files reliably.
    private func openRDP(host: String, port: UInt16) {
        let address = port == 3389 ? host : "\(host):\(port)"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(host)-\(port).rdp")
        let content = "full address:s:\(address)\nprompt for credentials:i:1\n"
        if (try? content.write(to: file, atomically: true, encoding: .utf8)) != nil,
           NSWorkspace.shared.urlForApplication(toOpen: file) != nil {
            NSWorkspace.shared.open(file)
        } else {
            copy(address)
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(String(localized: "Copied: \(text)"))
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            await Task.sleep(seconds: 2.2)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func openLocalNetworkSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Export

    func exportExcel(devices: [DiscoveredDevice], title: String, date: Date) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let safeTitle = title.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ",", with: "")
        panel.nameFieldStringValue = "Scanbox \(safeTitle) \(formatter.string(from: date)).xlsx"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = ExcelExporter.workbook(devices: devices, notes: notes, title: title, date: date)
        do {
            try data.write(to: url)
            showToast(String(localized: "Exported to Excel"))
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func exportCurrent() {
        let devices = filteredDevices.isEmpty ? currentDevices : filteredDevices
        guard !devices.isEmpty else { return }
        var title = liveTitle ?? "scan"
        var date = Date()
        if case .record(let id) = sidebarSelection, let context = modelContext,
           let record = try? context.fetch(FetchDescriptor<ScanRecord>(predicate: #Predicate { $0.id == id })).first {
            title = record.name
            date = record.date
        }
        exportExcel(devices: devices, title: title, date: date)
    }
}
