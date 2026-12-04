import XCTest
@testable import Scanbox

final class ExcelExporterTests: XCTestCase {
    func testWorkbookIsValidZip() throws {
        var device = DiscoveredDevice(ip: IPv4.parse("192.168.1.10")!)
        device.mac = "00:00:5e:00:53:10"
        device.vendor = "Dell"
        device.netbiosName = "PC-<001>&"
        device.addPort(80)
        let data = ExcelExporter.workbook(devices: [device], notes: [device.noteKey: "Test notu — ğüşıöç"], title: "Test", date: Date())

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scanbox-test.xlsx")
        try data.write(to: url)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-tq", url.path]
        try unzip.run()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0, "unzip -t must accept the package")

        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("PC-&lt;001&gt;&amp;"))
        XCTAssertTrue(text.contains("Test notu — ğüşıöç"))
        XCTAssertTrue(text.contains("http://192.168.1.10"))
    }

    func testColumnNames() {
        XCTAssertEqual(ExcelExporter.columnName(0), "A")
        XCTAssertEqual(ExcelExporter.columnName(25), "Z")
        XCTAssertEqual(ExcelExporter.columnName(26), "AA")
    }

    func testCRC32() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
    }
}
