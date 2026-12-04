import Foundation
import Darwin

/// Helpers for IPv4 addresses represented as host-order `UInt32`.
enum IPv4 {
    static func parse(_ text: String) -> UInt32? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isASCIIDigit), let octet = UInt32(part), octet <= 255 else { return nil }
            value = (value << 8) | octet
        }
        return value
    }

    static func string(_ ip: UInt32) -> String {
        "\(ip >> 24 & 0xFF).\(ip >> 16 & 0xFF).\(ip >> 8 & 0xFF).\(ip & 0xFF)"
    }

    /// Network-order `in_addr` for socket calls.
    static func inAddr(_ ip: UInt32) -> in_addr {
        in_addr(s_addr: ip.bigEndian)
    }

    static func fromInAddr(_ addr: in_addr) -> UInt32 {
        UInt32(bigEndian: addr.s_addr)
    }

    static func sockaddr(_ ip: UInt32, port: UInt16) -> sockaddr_in {
        var sa = sockaddr_in()
        sa.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sa.sin_family = sa_family_t(AF_INET)
        sa.sin_port = port.bigEndian
        sa.sin_addr = inAddr(ip)
        return sa
    }

    static func mask(prefix: Int) -> UInt32 {
        prefix <= 0 ? 0 : (prefix >= 32 ? 0xFFFF_FFFF : ~UInt32(0) << UInt32(32 - prefix))
    }

    /// Reverse-lookup name for PTR queries, e.g. `4.3.2.1.in-addr.arpa.`
    static func reverseName(_ ip: UInt32) -> String {
        "\(ip & 0xFF).\(ip >> 8 & 0xFF).\(ip >> 16 & 0xFF).\(ip >> 24 & 0xFF).in-addr.arpa."
    }

    static func isPrivate(_ ip: UInt32) -> Bool {
        (ip & 0xFF00_0000) == 0x0A00_0000 || (ip & 0xFFF0_0000) == 0xAC10_0000 || (ip & 0xFFFF_0000) == 0xC0A8_0000
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
