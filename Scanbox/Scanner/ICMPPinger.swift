import Foundation
import Darwin

/// Unprivileged ICMP echo sweep using a `SOCK_DGRAM` ICMP socket (no root needed on macOS).
enum ICMPPinger {
    struct Reply: Sendable {
        let ip: UInt32
        let ttl: Int?
        let rtt: Double
    }

    /// Blocking. Sends echo requests to every target (optionally in several rounds)
    /// and reports replies through `onReply` as they arrive.
    static func sweep(targets: [UInt32], rounds: Int = 2, timeout: Double = 1.2,
                      cancel: CancelFlag, onReply: (Reply) -> Void) {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var bufferSize: Int32 = 1 << 20
        setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &bufferSize, socklen_t(MemoryLayout<Int32>.size))

        let identifier = UInt16.random(in: 1...UInt16.max)
        let targetSet = Set(targets)
        var answered = Set<UInt32>()
        var sentAt: [UInt32: Double] = [:]
        var buffer = [UInt8](repeating: 0, count: 2048)

        func drain() {
            while true {
                var from = sockaddr_in()
                var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let n = buffer.withUnsafeMutableBytes { raw in
                    withUnsafeMutablePointer(to: &from) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            recvfrom(fd, raw.baseAddress, raw.count, 0, $0, &fromLen)
                        }
                    }
                }
                guard n > 0 else { return }
                let ip = IPv4.fromInAddr(from.sin_addr)
                guard targetSet.contains(ip), !answered.contains(ip) else { continue }
                var offset = 0
                var ttl: Int?
                // macOS delivers the IPv4 header on SOCK_DGRAM ICMP sockets.
                if n >= 20, buffer[0] >> 4 == 4 {
                    offset = Int(buffer[0] & 0x0F) * 4
                    ttl = Int(buffer[8])
                }
                guard n >= offset + 8, buffer[offset] == 0 /* echo reply */ else { continue }
                answered.insert(ip)
                let rtt = sentAt[ip].map { monotonicNow() - $0 } ?? 0
                onReply(Reply(ip: ip, ttl: ttl, rtt: rtt))
            }
        }

        func waitReadable(_ milliseconds: Int32) {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            if poll(&pfd, 1, milliseconds) > 0 { drain() }
        }

        var sequence: UInt16 = 0
        for round in 0..<max(1, rounds) {
            let pending = targets.filter { !answered.contains($0) }
            if pending.isEmpty || cancel.isCancelled { break }
            for (index, ip) in pending.enumerated() {
                if cancel.isCancelled { return }
                sequence &+= 1
                var packet = makeEchoRequest(identifier: identifier, sequence: sequence)
                var address = IPv4.sockaddr(ip, port: 0)
                sentAt[ip] = monotonicNow()
                _ = packet.withUnsafeMutableBytes { raw in
                    withUnsafePointer(to: &address) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            sendto(fd, raw.baseAddress, raw.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
                // Pace roughly 1 packet/ms and read replies in between.
                if index % 2 == 0 { waitReadable(1) } else { drain() }
            }
            let deadline = monotonicNow() + timeout * (round == 0 ? 1 : 0.8)
            while monotonicNow() < deadline, !cancel.isCancelled {
                waitReadable(50)
            }
        }
    }

    static func makeEchoRequest(identifier: UInt16, sequence: UInt16) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: 8 + 24)
        packet[0] = 8 // echo request
        packet[4] = UInt8(identifier >> 8); packet[5] = UInt8(identifier & 0xFF)
        packet[6] = UInt8(sequence >> 8); packet[7] = UInt8(sequence & 0xFF)
        let payload = Array("scanbox-icmp-probe-0001".utf8)
        for (i, byte) in payload.prefix(24).enumerated() { packet[8 + i] = byte }
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8); packet[3] = UInt8(sum & 0xFF)
        return packet
    }

    static func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i + 1 < data.count {
            sum += UInt32(data[i]) << 8 | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count { sum += UInt32(data[i]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum & 0xFFFF)
    }
}
