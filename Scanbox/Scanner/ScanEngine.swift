import Foundation
import AppKit

enum ScanMode: String, Codable, CaseIterable, Sendable {
    case normal, customPorts, allPorts, arpOnly
}

struct ScanOptions: Sendable {
    var mode: ScanMode = .normal
    var customPorts: [UInt16] = []
    var portTimeout: Double = 0.9

    var ports: [UInt16] {
        switch mode {
        case .normal: PortCatalog.normalPorts
        case .customPorts: customPorts
        case .allPorts: Array(1...65535)
        case .arpOnly: []
        }
    }
}

enum ScanPhase: String, Sendable {
    case preparing, discovering, scanningPorts, enriching, finished, cancelled

    var label: String {
        switch self {
        case .preparing: String(localized: "Preparing…")
        case .discovering: String(localized: "Discovering devices…")
        case .scanningPorts: String(localized: "Scanning services…")
        case .enriching: String(localized: "Collecting details…")
        case .finished: String(localized: "Scan complete")
        case .cancelled: String(localized: "Scan stopped")
        }
    }
}

struct ScanSnapshot: Sendable {
    var devices: [DiscoveredDevice]
    var phase: ScanPhase
    var fraction: Double
    var aliveCount: Int
    var localNetworkBlocked: Bool
}

/// Orchestrates discovery → port scan → enrichment and publishes throttled snapshots.
final class ScanEngine: @unchecked Sendable {
    let targets: [UInt32]
    let options: ScanOptions

    private let cancelFlag = CancelFlag()
    private let devices = Locked<[UInt32: DiscoveredDevice]>([:])
    private let staleDevices = Locked<[UInt32: DiscoveredDevice]>([:])
    private let status = Locked<(phase: ScanPhase, fraction: Double)>((.preparing, 0))
    private let unreachableCount = Locked(0)
    private let probeCount = Locked(0)
    private let targetSet: Set<UInt32>

    init(targets: [UInt32], options: ScanOptions) {
        self.targets = targets
        self.options = options
        self.targetSet = Set(targets)
    }

    func stop() { cancelFlag.cancel() }

    func run() -> AsyncStream<ScanSnapshot> {
        AsyncStream { continuation in
            let finished = Locked(false)
            let worker = Task.detached(priority: .userInitiated) { [self] in
                await execute()
                finished.withLock { $0 = true }
                if cancelFlag.isCancelled { setStatus(.cancelled, 1) } else { setStatus(.finished, 1) }
                continuation.yield(snapshot(final: true))
                continuation.finish()
            }
            let ticker = Task.detached { [self] in
                while !finished.current && !Task.isCancelled {
                    continuation.yield(snapshot(final: false))
                    await Task.sleep(seconds: 0.3)
                }
            }
            continuation.onTermination = { [self] _ in
                cancelFlag.cancel()
                ticker.cancel()
                _ = worker
            }
        }
    }

    // MARK: - State helpers

    private func setStatus(_ phase: ScanPhase, _ fraction: Double) {
        status.withLock { $0 = (phase, min(1, max(0, fraction))) }
    }

    private func setFraction(_ fraction: Double) {
        status.withLock { $0.fraction = min(1, max($0.fraction, fraction)) }
    }

    private func update(_ ip: UInt32, source: String? = nil, _ body: (inout DiscoveredDevice) -> Void = { _ in }) {
        devices.withLock { all in
            var device = all[ip] ?? DiscoveredDevice(ip: ip)
            if let source { device.addSource(source) }
            body(&device)
            all[ip] = device
        }
    }

    private func snapshot(final: Bool) -> ScanSnapshot {
        let current = devices.current
        var list = Array(current.values)
        if final {
            list += staleDevices.current.values.filter { current[$0.ip] == nil }
        }
        list.sort { $0.ip < $1.ip }
        if !final {
            // Live preview: fill vendor and guess the type so icons appear while scanning.
            for i in list.indices where !list[i].isSelf {
                if list[i].vendor == nil, let mac = list[i].mac { list[i].vendor = OUIDatabase.shared.vendor(for: mac) }
                list[i].kind = DeviceClassifier.classify(list[i])
            }
        }
        let s = status.current
        let probes = probeCount.current, unreachable = unreachableCount.current
        // If almost every probe failed instantly with "unreachable", macOS Local Network privacy is likely blocking us.
        let blocked = probes > 50 && current.isEmpty && unreachable > probes * 9 / 10
        return ScanSnapshot(devices: list, phase: s.phase, fraction: s.fraction,
                            aliveCount: current.values.filter(\.isOnline).count, localNetworkBlocked: blocked)
    }

    private var aliveIPs: [UInt32] { devices.current.keys.sorted() }

    // MARK: - Pipeline

    private func execute() async {
        NetworkInfo.raiseFileLimit()
        OUIDatabase.shared.preload()
        let interfaces = NetworkInfo.interfaces()
        let gateway = NetworkInfo.defaultGateway()
        let localTargets = targets.filter { ip in interfaces.contains { $0.contains(ip) } }
        let isLocal = Set(localTargets)
        let scanStartWall = Int(Date().timeIntervalSince1970)
        let isARPOnly = options.mode == .arpOnly

        addSelf(interfaces: interfaces)

        // Bonjour + SSDP run in the background during discovery (link-local only).
        let bonjourTask: Task<[UInt32: BonjourHostInfo], Never>? = localTargets.isEmpty ? nil : Task.detached { [cancelFlag] in
            await BonjourScanner().run(duration: isARPOnly ? 3.0 : 4.5, cancel: cancelFlag)
        }
        let ssdpTask: Task<[SSDPResponse], Never>? = (localTargets.isEmpty || isARPOnly) ? nil : Task.detached { [cancelFlag] in
            await runBlocking { SSDPProbe.search(duration: 3.5, cancel: cancelFlag) }
        }

        setStatus(.discovering, 0.01)
        let discoveryWeight = isARPOnly ? 0.9 : 0.3

        if isARPOnly {
            for round in 0..<2 where !cancelFlag.isCancelled {
                await runBlocking { [cancelFlag] in ARPNudge.send(targets: localTargets, cancel: cancelFlag) }
                setFraction(Double(round + 1) * 0.3)
                await Task.sleep(seconds: 0.8)
            }
            await Task.sleep(seconds: 1.2)
        } else {
            await discover(isLocal: isLocal, weight: discoveryWeight)
        }
        guard !cancelFlag.isCancelled else { return }

        // ARP cache → MAC addresses (and hosts that only answered ARP).
        applyARP(scanStartWall: scanStartWall, isLocal: isLocal)

        if let bonjour = await bonjourTask?.value { applyBonjour(bonjour) }
        if let ssdp = await ssdpTask?.value { await applySSDP(ssdp) }
        if let gateway, targetSet.contains(gateway), devices.current[gateway] != nil {
            update(gateway) { $0.isGateway = true }
        }
        setFraction(discoveryWeight)
        guard !cancelFlag.isCancelled else { return }

        if !isARPOnly {
            setStatus(.scanningPorts, discoveryWeight)
            await scanPorts(isLocal: isLocal, from: discoveryWeight, to: 0.85)
            guard !cancelFlag.isCancelled else { return }
            setStatus(.enriching, 0.86)
            await enrichHTTP()
        }

        setStatus(.enriching, max(status.current.fraction, 0.9))
        let names = await ReverseLookup.lookup(aliveIPs, timeout: 2.0, multicastFor: isLocal)
        for (ip, name) in names.dns { update(ip) { $0.dnsName = $0.dnsName ?? name } }
        for (ip, name) in names.mdns { update(ip) { $0.mdnsName = $0.mdnsName ?? BonjourScanner.prettyHost(name) } }

        finalizeDevices()
    }

    private func addSelf(interfaces: [LocalInterface]) {
        let model = NetworkInfo.hardwareModel()
        for interface in interfaces where targetSet.contains(interface.ip) {
            update(interface.ip, source: "self") { device in
                device.isSelf = true
                device.mac = interface.mac
                device.vendor = "Apple"
                device.model = model
                device.mdnsName = Host.current().localizedName
                device.kind = NetworkInfo.hasInternalBattery() || model.lowercased().contains("book") ? .laptop : .desktop
            }
        }
    }

    private func discover(isLocal: Set<UInt32>, weight: Double) async {
        let ports = targets.count > 2048 ? PortCatalog.discoveryPortsLarge : PortCatalog.discoveryPorts
        var probes: [TCPScanner.Probe] = []
        probes.reserveCapacity(targets.count * ports.count)
        for port in ports { for ip in targets { probes.append(.init(ip: ip, port: port)) } }
        let discoveryProbes = probes
        let total = Double(probes.count)
        let done = Locked(0)
        let targets = self.targets
        let cancel = cancelFlag

        await withTaskGroup(of: Void.self) { group in
            group.addTask { [self] in
                await runBlocking {
                    ICMPPinger.sweep(targets: targets, rounds: 2, timeout: 1.2, cancel: cancel) { reply in
                        self.update(reply.ip, source: "ICMP") { $0.ttl = reply.ttl; $0.rtt = reply.rtt }
                    }
                }
            }
            group.addTask { [self] in
                await runBlocking {
                    NetBIOSProbe.sweep(targets: targets, timeout: 1.5, cancel: cancel) { ip, info in
                        self.update(ip, source: "NetBIOS") { device in
                            device.netbiosName = info.name
                            device.workgroup = info.workgroup
                            if device.mac == nil { device.mac = info.mac }
                        }
                    }
                }
            }
            group.addTask { [self] in
                await runBlocking {
                    TCPScanner.scan(discoveryProbes, concurrency: 384, timeout: 1.0, cancel: cancel) { probe, state in
                        self.probeCount.withLock { $0 += 1 }
                        switch state {
                        case .open:
                            self.update(probe.ip, source: "TCP") { $0.addPort(probe.port) }
                        case .closed:
                            self.update(probe.ip, source: "TCP")
                        case .unreachable:
                            self.unreachableCount.withLock { $0 += 1 }
                        case .filtered:
                            break
                        }
                        let finished = done.withLock { value -> Int in value += 1; return value }
                        if finished % 64 == 0 { self.setFraction(weight * Double(finished) / total) }
                    }
                }
            }
        }
        // Give late ICMP/ARP replies a moment.
        await Task.sleep(seconds: 0.6)
    }

    private func applyARP(scanStartWall: Int, isLocal: Set<UInt32>) {
        let maxAge = NetworkInfo.arpMaxAge()
        let freshThreshold = scanStartWall + maxAge - 3
        for entry in NetworkInfo.arpTable() where targetSet.contains(entry.ip) {
            let mac = entry.mac
            let vendor = OUIDatabase.shared.vendor(for: mac)
            if devices.current[entry.ip] != nil {
                update(entry.ip) { device in
                    device.mac = mac
                    device.vendor = device.vendor ?? vendor
                }
            } else if entry.expire != 0 && entry.expire >= freshThreshold {
                update(entry.ip, source: "ARP") { device in
                    device.mac = mac
                    device.vendor = vendor
                }
            } else if !isLocal.isEmpty {
                // Seen recently but not answering now: show as offline.
                var device = DiscoveredDevice(ip: entry.ip)
                device.mac = mac
                device.vendor = vendor
                device.isOnline = false
                device.sources = ["ARP cache"]
                device.lastSeen = Date(timeIntervalSince1970: TimeInterval(max(0, entry.expire - maxAge)))
                staleDevices.withLock { $0[entry.ip] = device }
            }
        }
    }

    private func applyBonjour(_ info: [UInt32: BonjourHostInfo]) {
        for (ip, host) in info where targetSet.contains(ip) {
            update(ip, source: "mDNS") { device in
                if let hostname = host.hostname { device.mdnsName = device.mdnsName ?? hostname }
                device.model = device.model ?? host.model
                for service in host.services where !device.bonjourServices.contains(service) {
                    device.bonjourServices.append(service)
                }
            }
        }
    }

    private func applySSDP(_ responses: [SSDPResponse]) async {
        var locations: [UInt32: String] = [:]
        for response in responses where targetSet.contains(response.ip) {
            update(response.ip, source: "SSDP")
            if let location = response.location {
                // Prefer root device descriptions.
                if locations[response.ip] == nil || response.st == "upnp:rootdevice" { locations[response.ip] = location }
            }
        }
        await withTaskGroup(of: (UInt32, UPnPInfo?).self) { group in
            for (ip, location) in locations {
                group.addTask { (ip, await HTTPProbe.fetchUPnP(location)) }
            }
            for await (ip, info) in group {
                guard let info else { continue }
                update(ip) { device in
                    device.upnpName = info.friendlyName
                    device.upnpManufacturer = info.manufacturer
                    device.upnpModel = [info.modelName, info.modelDescription].compactMap { $0 }.first
                    device.upnpDeviceType = info.deviceType
                }
            }
        }
    }

    private func scanPorts(isLocal: Set<UInt32>, from start: Double, to end: Double) async {
        let hosts = devices.current.values.filter(\.isOnline).map(\.ip).sorted()
        let ports = options.ports
        guard !hosts.isEmpty, !ports.isEmpty else { return }
        var probes: [TCPScanner.Probe] = []
        probes.reserveCapacity(hosts.count * ports.count)
        for port in ports { for ip in hosts { probes.append(.init(ip: ip, port: port)) } }
        let portProbes = probes
        let total = Double(probes.count)
        let done = Locked(0)
        let concurrency = options.mode == .allPorts ? 1024 : 512
        let allLocal = hosts.allSatisfy(isLocal.contains)
        let timeout = allLocal ? options.portTimeout : max(options.portTimeout, 1.5)
        let cancel = cancelFlag
        await runBlocking { [self] in
            TCPScanner.scan(portProbes, concurrency: concurrency, timeout: timeout, cancel: cancel) { probe, state in
                if state == .open { self.update(probe.ip) { $0.addPort(probe.port) } }
                let finished = done.withLock { value -> Int in value += 1; return value }
                if finished % 256 == 0 { self.setFraction(start + (end - start) * Double(finished) / total) }
            }
        }
    }

    private func enrichHTTP() async {
        var jobs: [(UInt32, UInt16, URL)] = []
        for device in devices.current.values {
            for service in device.openPorts where service.scheme?.isWeb == true {
                if let url = service.url(host: device.ipString) { jobs.append((device.ip, service.port, url)) }
            }
        }
        guard !jobs.isEmpty else { return }
        await withTaskGroup(of: (UInt32, UInt16, HTTPInfo?).self) { group in
            var index = 0
            func next() {
                guard index < jobs.count else { return }
                let (ip, port, url) = jobs[index]; index += 1
                group.addTask { (ip, port, await HTTPProbe.fetch(url)) }
            }
            for _ in 0..<min(24, jobs.count) { next() }
            for await (ip, port, info) in group {
                if let info {
                    update(ip) { device in
                        guard let i = device.openPorts.firstIndex(where: { $0.port == port }) else { return }
                        device.openPorts[i].title = info.title ?? info.realm
                        device.openPorts[i].server = info.server
                    }
                }
                if cancelFlag.isCancelled { group.cancelAll(); break }
                next()
            }
        }
    }

    private func finalizeDevices() {
        devices.withLock { all in
            for (ip, var device) in all {
                if device.vendor == nil, let mac = device.mac { device.vendor = OUIDatabase.shared.vendor(for: mac) }
                device.openPorts.sort { $0.port < $1.port }
                if !device.isSelf { device.kind = DeviceClassifier.classify(device) }
                device.lastSeen = Date()
                all[ip] = device
            }
        }
        staleDevices.withLock { all in
            for (ip, var device) in all {
                device.kind = DeviceClassifier.classify(device)
                all[ip] = device
            }
        }
    }
}

extension DiscoveredDevice {
    mutating func addPort(_ port: UInt16) {
        guard !openPorts.contains(where: { $0.port == port }) else { return }
        let info = PortCatalog.info(for: port)
        openPorts.append(ServiceEntry(port: port, name: info?.name ?? "TCP \(port)", scheme: info?.scheme))
    }
}
