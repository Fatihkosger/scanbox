import Foundation
import dnssd
import Darwin

struct BonjourService: Sendable, Hashable, Codable {
    let instance: String
    let type: String          // e.g. "_airplay._tcp"
    let port: UInt16
    let txt: [String: String]
}

struct BonjourHostInfo: Sendable {
    var hostname: String?
    var services: [BonjourService] = []
    var model: String?
}

/// Thin wrapper that keeps dns_sd refs alive on one serial queue.
private final class DNSSDSession: @unchecked Sendable {
    let queue = DispatchQueue(label: "scanbox.dnssd")
    private var refs: [DNSServiceRef] = []
    private var retained: [AnyObject] = []
    private var stopped = false

    /// Must be called on `queue`.
    func add(_ ref: DNSServiceRef, context: AnyObject) {
        guard !stopped else { DNSServiceRefDeallocate(ref); return }
        DNSServiceSetDispatchQueue(ref, queue)
        refs.append(ref)
        retained.append(context)
    }

    var isStopped: Bool { stopped }

    func stop() {
        queue.sync {
            stopped = true
            for ref in refs { DNSServiceRefDeallocate(ref) }
            refs.removeAll()
            retained.removeAll()
        }
    }
}

/// Bonjour / mDNS discovery using the dns_sd C API (non-deprecated, no root needed).
final class BonjourScanner: @unchecked Sendable {
    static let defaultTypes: [String] = [
        "_airplay._tcp", "_raop._tcp", "_googlecast._tcp", "_ipp._tcp", "_ipps._tcp", "_printer._tcp",
        "_pdl-datastream._tcp", "_scanner._tcp", "_uscan._tcp", "_hap._tcp", "_hap._udp", "_homekit._tcp",
        "_matter._tcp", "_companion-link._tcp", "_apple-mobdev2._tcp", "_smb._tcp", "_afpovertcp._tcp",
        "_adisk._tcp", "_ssh._tcp", "_sftp-ssh._tcp", "_rfb._tcp", "_http._tcp", "_https._tcp",
        "_workstation._tcp", "_sleep-proxy._udp", "_spotify-connect._tcp", "_sonos._tcp", "_amzn-wplay._tcp",
        "_androidtvremote2._tcp", "_mediaremotetv._tcp", "_touch-able._tcp", "_daap._tcp", "_rtsp._tcp",
        "_axis-video._tcp", "_hue._tcp", "_esphomelib._tcp", "_miio._udp", "_viziocast._tcp", "_nvstream._tcp",
        "_webdav._tcp", "_rdlink._tcp", "_airport._tcp", "_home-sharing._tcp", "_meshcop._udp"
    ]

    private let session = DNSSDSession()
    // State below is only touched on session.queue.
    private var browsedTypes = Set<String>()
    private var resolvedKeys = Set<String>()
    private var addressQueried = Set<String>()
    private var deviceInfoQueried = Set<String>()
    private var hostIPs: [String: Set<UInt32>] = [:]
    private var services: [(host: String, service: BonjourService)] = []
    private var instanceHost: [String: String] = [:]
    private var deviceInfoModels: [String: String] = [:] // host -> model

    private final class Context {
        weak var owner: BonjourScanner?
        let a: String
        let b: String
        init(_ owner: BonjourScanner, _ a: String = "", _ b: String = "") { self.owner = owner; self.a = a; self.b = b }
    }

    /// Browses for `duration` seconds and returns what was learned, keyed by IPv4 address.
    func run(duration: Double, cancel: CancelFlag) async -> [UInt32: BonjourHostInfo] {
        session.queue.async { [self] in
            browse(type: "_services._dns-sd._udp", meta: true)
            for type in Self.defaultTypes { browse(type: type, meta: false) }
        }
        let deadline = monotonicNow() + duration
        while monotonicNow() < deadline && !cancel.isCancelled {
            await Task.sleep(seconds: 0.1)
        }
        session.stop()
        return session.queue.sync { assemble() }
    }

    // MARK: Browse

    private func browse(type: String, meta: Bool) {
        guard browsedTypes.insert(type).inserted else { return }
        var ref: DNSServiceRef?
        let ctx = Context(self, meta ? "meta" : "", type)
        let err = DNSServiceBrowse(&ref, 0, 0, type, "local.", { _, flags, interface, error, name, regtype, domain, context in
            guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
                  let context, let name, let regtype, let domain else { return }
            let ctx = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
            guard let owner = ctx.owner else { return }
            let serviceName = String(cString: name), reg = String(cString: regtype), dom = String(cString: domain)
            if ctx.a == "meta" {
                // e.g. name "_airplay", regtype "_tcp.local."
                let proto = reg.split(separator: ".").first.map(String.init) ?? "_tcp"
                owner.browse(type: "\(serviceName).\(proto)", meta: false)
            } else {
                owner.resolve(instance: serviceName, type: reg, domain: dom, interface: interface)
            }
        }, Unmanaged.passUnretained(ctx).toOpaque())
        if err == kDNSServiceErr_NoError, let ref { session.add(ref, context: ctx) }
    }

    // MARK: Resolve

    private func resolve(instance: String, type: String, domain: String, interface: UInt32) {
        let cleanType = type.replacingOccurrences(of: ".local.", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let key = "\(instance)|\(cleanType)"
        guard resolvedKeys.insert(key).inserted else { return }
        var ref: DNSServiceRef?
        let ctx = Context(self, instance, cleanType)
        let err = DNSServiceResolve(&ref, 0, interface, instance, type, domain, { _, _, interface, error, _, hosttarget, port, txtLen, txtRecord, context in
            guard error == kDNSServiceErr_NoError, let context, let hosttarget else { return }
            let ctx = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
            guard let owner = ctx.owner else { return }
            let txt = BonjourScanner.parseTXT(txtRecord, length: Int(txtLen))
            let host = String(cString: hosttarget)
            owner.didResolve(instance: ctx.a, type: ctx.b, host: host, port: UInt16(bigEndian: port), txt: txt, interface: interface)
        }, Unmanaged.passUnretained(ctx).toOpaque())
        if err == kDNSServiceErr_NoError, let ref { session.add(ref, context: ctx) }
    }

    private func didResolve(instance: String, type: String, host: String, port: UInt16, txt: [String: String], interface: UInt32) {
        let service = BonjourService(instance: instance, type: type, port: port, txt: txt)
        if !services.contains(where: { $0.host == host && $0.service.instance == instance && $0.service.type == type }) {
            services.append((host, service))
        }
        instanceHost[instance] = host
        queryAddress(host: host, interface: interface)
        queryDeviceInfo(instance: instance, host: host, interface: interface)
    }

    private func queryAddress(host: String, interface: UInt32) {
        guard addressQueried.insert(host).inserted else { return }
        var ref: DNSServiceRef?
        let ctx = Context(self, host)
        let err = DNSServiceGetAddrInfo(&ref, 0, interface, DNSServiceProtocol(kDNSServiceProtocol_IPv4), host, { _, _, _, error, _, address, _, context in
            guard error == kDNSServiceErr_NoError, let context, let address, address.pointee.sa_family == UInt8(AF_INET) else { return }
            let ctx = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { IPv4.fromInAddr($0.pointee.sin_addr) }
            ctx.owner?.hostIPs[ctx.a, default: []].insert(ip)
        }, Unmanaged.passUnretained(ctx).toOpaque())
        if err == kDNSServiceErr_NoError, let ref { session.add(ref, context: ctx) }
    }

    /// Apple devices publish `<name>._device-info._tcp.local.` TXT records with `model=…`.
    private func queryDeviceInfo(instance: String, host: String, interface: UInt32) {
        guard deviceInfoQueried.insert(instance).inserted else { return }
        var fullName = [CChar](repeating: 0, count: Int(kDNSServiceMaxDomainName))
        guard DNSServiceConstructFullName(&fullName, instance, "_device-info._tcp", "local.") == 0 else { return }
        var ref: DNSServiceRef?
        let ctx = Context(self, host)
        let err = DNSServiceQueryRecord(&ref, 0, interface, fullName, UInt16(kDNSServiceType_TXT), UInt16(kDNSServiceClass_IN), { _, _, _, error, _, _, _, rdlen, rdata, _, context in
            guard error == kDNSServiceErr_NoError, let context, let rdata else { return }
            let ctx = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
            let txt = BonjourScanner.parseTXT(rdata.assumingMemoryBound(to: UInt8.self), length: Int(rdlen))
            if let model = txt["model"], !model.isEmpty { ctx.owner?.deviceInfoModels[ctx.a] = model }
        }, Unmanaged.passUnretained(ctx).toOpaque())
        if err == kDNSServiceErr_NoError, let ref { session.add(ref, context: ctx) }
    }

    // MARK: Assemble

    private func assemble() -> [UInt32: BonjourHostInfo] {
        var result: [UInt32: BonjourHostInfo] = [:]
        for (host, service) in services {
            for ip in hostIPs[host] ?? [] {
                var info = result[ip] ?? BonjourHostInfo()
                if info.hostname == nil { info.hostname = Self.prettyHost(host) }
                if !info.services.contains(service) { info.services.append(service) }
                if info.model == nil { info.model = deviceInfoModels[host] ?? Self.modelFromTXT(service) }
                result[ip] = info
            }
        }
        return result
    }

    static func modelFromTXT(_ service: BonjourService) -> String? {
        for key in ["model", "am", "rpMd", "md", "ty", "usb_MDL", "product"] {
            if let value = service.txt[key], !value.isEmpty {
                return value.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            }
        }
        return nil
    }

    static func prettyHost(_ host: String) -> String {
        var name = host
        if name.hasSuffix(".") { name.removeLast() }
        if name.hasSuffix(".local") { name.removeLast(6) }
        return name
    }

    static func parseTXT(_ pointer: UnsafePointer<UInt8>?, length: Int) -> [String: String] {
        guard let pointer, length > 0 else { return [:] }
        let bytes = Array(UnsafeBufferPointer(start: pointer, count: length))
        var result: [String: String] = [:]
        var index = 0
        while index < bytes.count {
            let len = Int(bytes[index]); index += 1
            guard len > 0, index + len <= bytes.count else { index += len; continue }
            let entry = String(decoding: bytes[index..<index + len], as: UTF8.self)
            index += len
            if let eq = entry.firstIndex(of: "=") {
                result[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
            } else {
                result[entry] = ""
            }
        }
        return result
    }
}

// MARK: - Reverse lookups (unicast DNS + multicast DNS)

struct ReverseNames: Sendable {
    var dns: [UInt32: String] = [:]
    var mdns: [UInt32: String] = [:]
}

enum ReverseLookup {
    private final class Context {
        let ip: UInt32
        let multicast: Bool
        let results: Locked<ReverseNames>
        init(ip: UInt32, multicast: Bool, results: Locked<ReverseNames>) {
            self.ip = ip; self.multicast = multicast; self.results = results
        }
    }

    /// Issues PTR queries for every IP via the system resolver and (forced) mDNS.
    static func lookup(_ ips: [UInt32], timeout: Double, multicastFor: Set<UInt32>) async -> ReverseNames {
        let session = DNSSDSession()
        let results = Locked(ReverseNames())
        session.queue.async {
            for ip in ips {
                for multicast in [false, true] where !multicast || multicastFor.contains(ip) {
                    var ref: DNSServiceRef?
                    let ctx = Context(ip: ip, multicast: multicast, results: results)
                    let flags: DNSServiceFlags = multicast ? DNSServiceFlags(kDNSServiceFlagsForceMulticast) : 0
                    let err = DNSServiceQueryRecord(&ref, flags, 0, IPv4.reverseName(ip), UInt16(kDNSServiceType_PTR), UInt16(kDNSServiceClass_IN), { _, flags, _, error, _, _, _, rdlen, rdata, _, context in
                        guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0, let context, let rdata else { return }
                        let ctx = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
                        guard let name = ReverseLookup.decodeName(rdata.assumingMemoryBound(to: UInt8.self), length: Int(rdlen)), !name.isEmpty else { return }
                        ctx.results.withLock { names in
                            if ctx.multicast || name.hasSuffix(".local") {
                                if names.mdns[ctx.ip] == nil { names.mdns[ctx.ip] = name }
                            } else if names.dns[ctx.ip] == nil {
                                names.dns[ctx.ip] = name
                            }
                        }
                    }, Unmanaged.passUnretained(ctx).toOpaque())
                    if err == kDNSServiceErr_NoError, let ref { session.add(ref, context: ctx) }
                }
            }
        }
        await Task.sleep(seconds: timeout)
        session.stop()
        return results.current
    }

    static func decodeName(_ pointer: UnsafePointer<UInt8>, length: Int) -> String? {
        var labels: [String] = []
        var index = 0
        while index < length {
            let len = Int(pointer[index]); index += 1
            if len == 0 { break }
            guard len < 64, index + len <= length else { return nil }
            labels.append(String(decoding: UnsafeBufferPointer(start: pointer + index, count: len), as: UTF8.self))
            index += len
        }
        return labels.joined(separator: ".")
    }
}
