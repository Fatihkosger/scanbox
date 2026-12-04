import Foundation
import Darwin

/// Small helpers around a non-blocking UDP socket.
struct UDPSocket {
    let fd: Int32

    init?() {
        fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var size: Int32 = 1 << 20
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    func close() { Darwin.close(fd) }

    @discardableResult
    func send(_ bytes: [UInt8], to ip: UInt32, port: UInt16) -> Bool {
        var address = IPv4.sockaddr(ip, port: port)
        let sent = bytes.withUnsafeBytes { raw in
            withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, raw.baseAddress, raw.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == bytes.count
    }

    /// Reads every datagram currently queued.
    func drain(_ handler: (UInt32, [UInt8]) -> Void) {
        var buffer = [UInt8](repeating: 0, count: 9000)
        while true {
            var from = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = buffer.withUnsafeMutableBytes { raw in
                withUnsafeMutablePointer(to: &from) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(fd, raw.baseAddress, raw.count, 0, $0, &len)
                    }
                }
            }
            guard n > 0 else { return }
            handler(IPv4.fromInAddr(from.sin_addr), Array(buffer.prefix(n)))
        }
    }

    func wait(milliseconds: Int32) -> Bool {
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&pfd, 1, milliseconds) > 0
    }
}

// MARK: - NetBIOS (NBSTAT) name query, UDP 137

struct NetBIOSInfo: Sendable, Equatable {
    var name: String?
    var workgroup: String?
    var mac: String?
}

enum NetBIOSProbe {
    static let query: [UInt8] = {
        var packet: [UInt8] = [0x13, 0x37, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20]
        // Encoded wildcard name "*" padded with NULs (first-level encoding).
        var raw = [UInt8](repeating: 0, count: 16)
        raw[0] = UInt8(ascii: "*")
        for byte in raw {
            packet.append(UInt8(ascii: "A") + (byte >> 4))
            packet.append(UInt8(ascii: "A") + (byte & 0x0F))
        }
        packet += [0x00, 0x00, 0x21, 0x00, 0x01] // NBSTAT, IN
        return packet
    }()

    /// Blocking: sends an NBSTAT query to each target (this also nudges the kernel to ARP them)
    /// and collects answers for `timeout` seconds after the last packet.
    static func sweep(targets: [UInt32], timeout: Double, cancel: CancelFlag,
                      onReply: (UInt32, NetBIOSInfo) -> Void) {
        guard let sock = UDPSocket() else { return }
        defer { sock.close() }
        let targetSet = Set(targets)
        var seen = Set<UInt32>()
        let handler: (UInt32, [UInt8]) -> Void = { ip, data in
            guard targetSet.contains(ip), !seen.contains(ip), let info = parse(data) else { return }
            seen.insert(ip)
            onReply(ip, info)
        }
        for (index, ip) in targets.enumerated() {
            if cancel.isCancelled { return }
            sock.send(query, to: ip, port: 137)
            if index % 4 == 0 { if sock.wait(milliseconds: 1) { sock.drain(handler) } }
        }
        let deadline = monotonicNow() + timeout
        while monotonicNow() < deadline, !cancel.isCancelled {
            if sock.wait(milliseconds: 50) { sock.drain(handler) }
        }
    }

    static func parse(_ data: [UInt8]) -> NetBIOSInfo? {
        guard data.count > 57 else { return nil }
        var offset = 12
        // Skip the question/answer name (length-prefixed labels or a pointer).
        while offset < data.count {
            let len = Int(data[offset])
            if len == 0 { offset += 1; break }
            if len & 0xC0 == 0xC0 { offset += 2; break }
            offset += len + 1
        }
        offset += 2 + 2 + 4 + 2 // type, class, ttl, rdlength
        guard offset < data.count else { return nil }
        let count = Int(data[offset]); offset += 1
        var info = NetBIOSInfo()
        for _ in 0..<count {
            guard offset + 18 <= data.count else { break }
            let nameBytes = data[offset..<offset + 15]
            let suffix = data[offset + 15]
            let flags = UInt16(data[offset + 16]) << 8 | UInt16(data[offset + 17])
            offset += 18
            let name = String(decoding: nameBytes, as: UTF8.self).trimmingCharacters(in: .whitespaces.union(.controlCharacters))
            guard !name.isEmpty else { continue }
            let isGroup = flags & 0x8000 != 0
            if suffix == 0x00 && !isGroup && info.name == nil { info.name = name }
            if suffix == 0x00 && isGroup && info.workgroup == nil { info.workgroup = name }
        }
        if offset + 6 <= data.count {
            let mac = MAC.format(Array(data[offset..<offset + 6]))
            if mac != "00:00:00:00:00:00" { info.mac = mac }
        }
        return info.name == nil && info.workgroup == nil ? nil : info
    }
}

// MARK: - UDP "nudge" used by the ARP scan

enum ARPNudge {
    /// Sends a tiny datagram to every target so the kernel resolves their MAC addresses.
    static func send(targets: [UInt32], cancel: CancelFlag) {
        guard let sock = UDPSocket() else { return }
        defer { sock.close() }
        for (index, ip) in targets.enumerated() {
            if cancel.isCancelled { return }
            sock.send([0], to: ip, port: 9) // discard
            if index % 8 == 7 { usleep(1000) }
        }
    }
}

// MARK: - SSDP / UPnP discovery

struct SSDPResponse: Sendable, Hashable {
    let ip: UInt32
    let location: String?
    let server: String?
    let st: String?
}

enum SSDPProbe {
    static func search(duration: Double, cancel: CancelFlag) -> [SSDPResponse] {
        guard let sock = UDPSocket() else { return [] }
        defer { sock.close() }
        var ttl: UInt8 = 2
        setsockopt(sock.fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        let group = IPv4.parse("239.255.255.250")!
        let targets = ["ssdp:all", "upnp:rootdevice"]
        var responses = Set<SSDPResponse>()
        for (round, st) in (targets + targets).enumerated() {
            let message = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(st)\r\nUSER-AGENT: macOS/14 UPnP/1.1 Scanbox/0.0.1\r\n\r\n"
            sock.send(Array(message.utf8), to: group, port: 1900)
            _ = round
            usleep(100_000)
        }
        let deadline = monotonicNow() + duration
        while monotonicNow() < deadline, !cancel.isCancelled {
            if sock.wait(milliseconds: 100) {
                sock.drain { ip, data in
                    let text = String(decoding: data, as: UTF8.self)
                    var headers: [String: String] = [:]
                    for line in text.components(separatedBy: "\r\n") {
                        guard let colon = line.firstIndex(of: ":") else { continue }
                        let key = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
                        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[key] = value
                    }
                    responses.insert(SSDPResponse(ip: ip, location: headers["LOCATION"], server: headers["SERVER"], st: headers["ST"]))
                }
            }
        }
        return Array(responses)
    }
}
