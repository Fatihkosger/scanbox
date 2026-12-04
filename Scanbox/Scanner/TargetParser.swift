import Foundation

/// Parses target expressions such as
/// `192.168.1.1-254`, `192.168.1.0/24`, `10.0.0.5`, `10.0.0.1-10.0.0.40`, `10.0.1-3.1-254`
/// separated by commas, semicolons, whitespace or new lines.
struct TargetParser {
    static let maxAddresses = 131_072

    struct Result: Equatable {
        var addresses: [UInt32]
        var groups: [String]
    }

    enum ParseError: Error, Equatable, LocalizedError {
        case empty
        case invalid(String)
        case tooMany(Int)

        var errorDescription: String? {
            switch self {
            case .empty: return String(localized: "Enter an IP range to scan")
            case .invalid(let token): return String(localized: "Invalid range: \(token)")
            case .tooMany(let count): return String(localized: "Too many addresses (\(count)). The limit is 131072.")
            }
        }
    }

    static func parse(_ text: String) throws -> Result {
        let separators = CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)
        let tokens = text.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { throw ParseError.empty }

        var seen = Set<UInt32>()
        var ordered: [UInt32] = []
        var groups: [String] = []
        for token in tokens {
            guard let range = try parseToken(token) else { throw ParseError.invalid(token) }
            groups.append(token)
            for ip in range where seen.insert(ip).inserted {
                ordered.append(ip)
            }
            if ordered.count > maxAddresses { throw ParseError.tooMany(ordered.count) }
        }
        return Result(addresses: ordered, groups: groups)
    }

    /// Returns a lazily enumerable list of addresses for one token.
    private static func parseToken(_ token: String) throws -> [UInt32]? {
        if token.contains("/") {
            let parts = token.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let base = IPv4.parse(String(parts[0])),
                  let prefix = Int(parts[1]), (0...32).contains(prefix) else { return nil }
            let mask = IPv4.mask(prefix: prefix)
            let network = base & mask
            let broadcast = network | ~mask
            let size = UInt64(broadcast) - UInt64(network) + 1
            guard size <= UInt64(maxAddresses) + 2 else { throw ParseError.tooMany(Int(min(size, UInt64(Int.max)))) }
            if prefix >= 31 { return Array(network...broadcast) }
            return Array((network + 1)...(broadcast - 1))
        }

        // Full range: a.b.c.d-e.f.g.h
        let halves = token.split(separator: "-", omittingEmptySubsequences: false)
        if halves.count == 2, let start = IPv4.parse(String(halves[0])), let end = IPv4.parse(String(halves[1])) {
            guard start <= end else { return nil }
            guard UInt64(end) - UInt64(start) < UInt64(maxAddresses) else { throw ParseError.tooMany(Int(UInt64(end) - UInt64(start) + 1)) }
            return Array(start...end)
        }

        // Octet ranges: each octet is N, N-M or *
        let octets = token.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        var ranges: [ClosedRange<UInt32>] = []
        for (index, octet) in octets.enumerated() {
            if octet == "*" {
                ranges.append(index == 3 ? 1...254 : 0...255)
                continue
            }
            let bounds = octet.split(separator: "-", omittingEmptySubsequences: false)
            guard (1...2).contains(bounds.count) else { return nil }
            var values: [UInt32] = []
            for bound in bounds {
                guard !bound.isEmpty, bound.count <= 3, bound.allSatisfy(\.isASCIIDigit),
                      let value = UInt32(bound), value <= 255 else { return nil }
                values.append(value)
            }
            let low = values[0], high = values.last!
            guard low <= high else { return nil }
            ranges.append(low...high)
        }
        let total = ranges.reduce(UInt64(1)) { $0 * UInt64($1.count) }
        guard total <= UInt64(maxAddresses) else { throw ParseError.tooMany(Int(total)) }
        var result: [UInt32] = []
        result.reserveCapacity(Int(total))
        for a in ranges[0] { for b in ranges[1] { for c in ranges[2] { for d in ranges[3] {
            result.append(a << 24 | b << 16 | c << 8 | d)
        } } } }
        return result
    }
}

/// Parses port expressions like `22,80,443,8000-8100` or `all`.
struct PortSpecParser {
    enum ParseError: Error, Equatable, LocalizedError {
        case empty
        case invalid(String)

        var errorDescription: String? {
            switch self {
            case .empty: return String(localized: "Enter ports to scan")
            case .invalid(let token): return String(localized: "Invalid port: \(token)")
            }
        }
    }

    static func parse(_ text: String) throws -> [UInt16] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "all" || trimmed == "*" || trimmed == "tümü" { return Array(1...65535) }
        let separators = CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines)
        let tokens = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { throw ParseError.empty }
        var set = Set<UInt16>()
        for token in tokens {
            let bounds = token.split(separator: "-", omittingEmptySubsequences: false)
            guard (1...2).contains(bounds.count),
                  let low = UInt16(bounds[0]), let high = UInt16(bounds.last!),
                  low >= 1, low <= high else { throw ParseError.invalid(token) }
            for port in low...high { set.insert(port) }
        }
        return set.sorted()
    }
}
