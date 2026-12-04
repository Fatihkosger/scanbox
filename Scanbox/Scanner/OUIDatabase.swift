import Foundation

enum MAC {
    static func format(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Normalises `0:0:5e:0:53:1` style strings to `00:00:5e:00:53:01`.
    static func normalize(_ text: String) -> String? {
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard let byte = UInt8(part, radix: 16) else { return nil }
            bytes.append(byte)
        }
        return format(bytes)
    }

    /// Locally administered (randomised / "private Wi-Fi address") MAC.
    static func isRandomized(_ mac: String) -> Bool {
        guard let first = UInt8(mac.prefix(2), radix: 16) else { return false }
        return first & 0x02 != 0
    }

    static func prefix(_ mac: String) -> String {
        mac.replacingOccurrences(of: ":", with: "").prefix(6).uppercased()
    }
}

/// IEEE MA-L vendor lookup backed by the bundled `oui.tsv`.
final class OUIDatabase: @unchecked Sendable {
    static let shared = OUIDatabase()

    private let lock = NSLock()
    private var table: [String: String]?

    private func load() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let table { return table }
        var result: [String: String] = [:]
        if let url = Bundle.main.url(forResource: "oui", withExtension: "tsv"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            result.reserveCapacity(41_000)
            text.enumerateLines { line, _ in
                guard let tab = line.firstIndex(of: "\t") else { return }
                result[String(line[..<tab])] = String(line[line.index(after: tab)...])
            }
        }
        table = result
        return result
    }

    func preload() { _ = load() }

    func vendor(for mac: String) -> String? {
        guard !MAC.isRandomized(mac) else { return nil }
        return load()[MAC.prefix(mac)]
    }
}
