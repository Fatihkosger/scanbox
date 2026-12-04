import Foundation

/// Minimal ZIP writer (stored, no compression) – enough for Office Open XML packages.
struct ZipWriter {
    private struct Entry {
        let name: [UInt8]
        let crc: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private var data = Data()
    private var entries: [Entry] = []

    // 2026-01-01 00:00 in MS-DOS format; fixed so output is deterministic.
    private let dosTime: UInt16 = 0
    private let dosDate: UInt16 = UInt16((2026 - 1980) << 9 | 1 << 5 | 1)

    mutating func add(_ path: String, _ content: Data) {
        let name = Array(path.utf8)
        let crc = CRC32.checksum(content)
        let offset = UInt32(data.count)
        append32(0x0403_4B50)
        append16(20)            // version needed
        append16(0x0800)        // UTF-8 names
        append16(0)             // stored
        append16(dosTime); append16(dosDate)
        append32(crc)
        append32(UInt32(content.count)); append32(UInt32(content.count))
        append16(UInt16(name.count)); append16(0)
        data.append(contentsOf: name)
        data.append(content)
        entries.append(Entry(name: name, crc: crc, size: UInt32(content.count), offset: offset))
    }

    mutating func add(_ path: String, _ text: String) { add(path, Data(text.utf8)) }

    mutating func finish() -> Data {
        let centralStart = UInt32(data.count)
        for entry in entries {
            append32(0x0201_4B50)
            append16(20); append16(20)
            append16(0x0800); append16(0)
            append16(dosTime); append16(dosDate)
            append32(entry.crc)
            append32(entry.size); append32(entry.size)
            append16(UInt16(entry.name.count))
            append16(0); append16(0); append16(0); append16(0)
            append32(0)
            append32(entry.offset)
            data.append(contentsOf: entry.name)
        }
        let centralSize = UInt32(data.count) - centralStart
        append32(0x0605_4B50)
        append16(0); append16(0)
        append16(UInt16(entries.count)); append16(UInt16(entries.count))
        append32(centralSize); append32(centralStart)
        append16(0)
        return data
    }

    private mutating func append16(_ value: UInt16) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private mutating func append32(_ value: UInt32) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }
}
