import Foundation
import Darwin
import IOKit.ps

struct LocalInterface: Hashable, Sendable {
    let name: String
    let ip: UInt32
    let netmask: UInt32
    let mac: String?

    var network: UInt32 { ip & netmask }
    var prefixLength: Int { netmask.nonzeroBitCount }
    var cidr: String { "\(IPv4.string(network))/\(prefixLength)" }

    func contains(_ address: UInt32) -> Bool { address & netmask == network }
}

struct ARPEntry: Sendable {
    let ip: UInt32
    let mac: String
    /// Calendar time (seconds since 1970) when the entry expires; 0 = permanent.
    let expire: Int
    let interfaceIndex: UInt16
}

enum NetworkInfo {
    /// Active IPv4 interfaces (excluding loopback and point-to-point tunnels).
    static func interfaces() -> [LocalInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var macs: [String: String] = [:]
        var candidates: [(String, UInt32, UInt32)] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let ifa = entry.pointee
            cursor = ifa.ifa_next
            guard let addr = ifa.ifa_addr else { continue }
            let name = String(cString: ifa.ifa_name)
            let flags = Int32(ifa.ifa_flags)
            if addr.pointee.sa_family == UInt8(AF_LINK) {
                addr.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { sdl in
                    if let mac = macString(from: sdl), mac != "00:00:00:00:00:00" { macs[name] = mac }
                }
                continue
            }
            guard addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0,
                  flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                  let maskPtr = ifa.ifa_netmask else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { IPv4.fromInAddr($0.pointee.sin_addr) }
            let mask = maskPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { IPv4.fromInAddr($0.pointee.sin_addr) }
            // Skip link-local 169.254/16
            if ip & 0xFFFF_0000 == 0xA9FE_0000 { continue }
            candidates.append((name, ip, mask))
        }
        return candidates.map { LocalInterface(name: $0.0, ip: $0.1, netmask: $0.2, mac: macs[$0.0]) }
            .sorted { lhs, rhs in
                // Prefer en0, en1 … first
                let l = lhs.name.hasPrefix("en") ? 0 : 1, r = rhs.name.hasPrefix("en") ? 0 : 1
                return l == r ? lhs.name < rhs.name : l < r
            }
    }

    /// Suggested default target (the primary interface's subnet).
    static func suggestedTarget() -> String? {
        guard let primary = interfaces().first else { return nil }
        if primary.prefixLength >= 24 { return primary.cidr }
        // For big subnets suggest the /24 the Mac lives in.
        return "\(IPv4.string(primary.ip & 0xFFFF_FF00))/24"
    }

    static func macString(from sdl: UnsafePointer<sockaddr_dl>) -> String? {
        let alen = Int(sdl.pointee.sdl_alen)
        guard alen == 6 else { return nil }
        let nlen = Int(sdl.pointee.sdl_nlen)
        // sdl_data starts 8 bytes into sockaddr_dl; the link address follows the interface name.
        // Read through the raw pointer because sdl_data is declared shorter than the real payload.
        let base = UnsafeRawPointer(sdl).advanced(by: 8 + nlen)
        let bytes = (0..<6).map { base.load(fromByteOffset: $0, as: UInt8.self) }
        return MAC.format(bytes)
    }

    private static func roundup(_ length: Int) -> Int {
        length > 0 ? 1 + ((length - 1) | (MemoryLayout<UInt32>.size - 1)) : MemoryLayout<UInt32>.size
    }

    private static func routeDump(flags: Int32) -> [UInt8] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, flags]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: length + 4096)
        length = buffer.count
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [] }
        return Array(buffer.prefix(length))
    }

    /// Reads the kernel ARP cache (no root required).
    static func arpTable() -> [ARPEntry] {
        let buffer = routeDump(flags: RTF_LLINFO)
        var entries: [ARPEntry] = []
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            let headerSize = MemoryLayout<rt_msghdr>.size
            while offset + headerSize <= raw.count {
                let rtm = base.advanced(by: offset).loadUnaligned(as: rt_msghdr.self)
                let msgLen = Int(rtm.rtm_msglen)
                guard msgLen > 0 else { break }
                defer { offset += msgLen }
                let sinPtr = base.advanced(by: offset + headerSize)
                let sin = sinPtr.loadUnaligned(as: sockaddr_in.self)
                guard sin.sin_family == UInt8(AF_INET) else { continue }
                let sdlPtr = sinPtr.advanced(by: roundup(Int(sin.sin_len)))
                guard offset + headerSize + roundup(Int(sin.sin_len)) + 8 <= raw.count else { continue }
                let sdl = sdlPtr.assumingMemoryBound(to: sockaddr_dl.self)
                guard sdl.pointee.sdl_family == UInt8(AF_LINK),
                      let mac = macString(from: sdl), mac != "ff:ff:ff:ff:ff:ff" else { continue }
                let ip = IPv4.fromInAddr(sin.sin_addr)
                entries.append(ARPEntry(ip: ip, mac: mac, expire: Int(rtm.rtm_rmx.rmx_expire), interfaceIndex: rtm.rtm_index))
            }
        }
        return entries
    }

    /// Default IPv4 gateway from the routing table.
    static func defaultGateway() -> UInt32? {
        let buffer = routeDump(flags: RTF_GATEWAY)
        var result: UInt32?
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            let headerSize = MemoryLayout<rt_msghdr>.size
            while offset + headerSize <= raw.count, result == nil {
                let rtm = base.advanced(by: offset).loadUnaligned(as: rt_msghdr.self)
                let msgLen = Int(rtm.rtm_msglen)
                guard msgLen > 0 else { break }
                defer { offset += msgLen }
                var cursor = offset + headerSize
                var dst: UInt32?, gateway: UInt32?, maskIsZero = true
                for bit in 0..<8 where rtm.rtm_addrs & (1 << bit) != 0 {
                    guard cursor < offset + msgLen else { break }
                    let saLen = Int(raw[cursor])
                    let family = raw[cursor + 1]
                    if bit == 0, family == UInt8(AF_INET) {
                        dst = IPv4.fromInAddr(base.advanced(by: cursor).loadUnaligned(as: sockaddr_in.self).sin_addr)
                    } else if bit == 1, family == UInt8(AF_INET) {
                        gateway = IPv4.fromInAddr(base.advanced(by: cursor).loadUnaligned(as: sockaddr_in.self).sin_addr)
                    } else if bit == 2, saLen > 4 {
                        // netmask: any non-zero byte after the header means it's not a default route
                        for i in 4..<min(saLen, 8) where raw[cursor + i] != 0 { maskIsZero = false }
                    }
                    cursor += roundup(saLen)
                }
                if dst == 0, maskIsZero, let gateway, gateway != 0 { result = gateway }
            }
        }
        return result
    }

    static func arpMaxAge() -> Int {
        var age: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("net.link.ether.inet.max_age", &age, &size, nil, 0) == 0, age > 0 else { return 1200 }
        return Int(age)
    }

    /// Hardware model, e.g. "MacBookPro18,3" or "Mac14,3".
    static func hardwareModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    /// True on MacBooks (used to pick the laptop icon for this Mac).
    static func hasInternalBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        for source in list {
            if let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                return true
            }
        }
        return false
    }

    /// Raises the soft open-file limit so the port scanner can keep many sockets in flight.
    static func raiseFileLimit(to desired: rlim_t = 8192) {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return }
        let target = min(desired, limit.rlim_max)
        if limit.rlim_cur < target {
            limit.rlim_cur = target
            setrlimit(RLIMIT_NOFILE, &limit)
        }
    }

    static func currentFileLimit() -> Int {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return 256 }
        return Int(min(limit.rlim_cur, 1 << 20))
    }
}
