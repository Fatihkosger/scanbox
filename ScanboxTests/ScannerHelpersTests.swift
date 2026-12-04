import XCTest
@testable import Scanbox

final class ScannerHelpersTests: XCTestCase {
    func testMACHelpers() {
        XCTAssertEqual(MAC.normalize("0:0:5e:0:53:1"), "00:00:5e:00:53:01")
        XCTAssertTrue(MAC.isRandomized("12:34:56:78:9a:bc"))
        XCTAssertFalse(MAC.isRandomized("00:00:5e:00:53:01"))
        XCTAssertEqual(MAC.prefix("00:00:5e:00:53:01"), "00005E")
    }

    func testVendorLookup() {
        XCTAssertEqual(OUIDatabase.shared.vendor(for: "b8:27:eb:00:00:01"), "Raspberry Pi Foundation")
        XCTAssertNil(OUIDatabase.shared.vendor(for: "12:34:56:78:9a:bc"))
    }

    func testICMPChecksum() {
        let packet = ICMPPinger.makeEchoRequest(identifier: 0x1234, sequence: 1)
        XCTAssertEqual(ICMPPinger.checksum(packet), 0, "A packet including its checksum must sum to zero")
    }

    func testNetBIOSQueryShape() {
        XCTAssertEqual(NetBIOSProbe.query.count, 50)
        XCTAssertEqual(Array(NetBIOSProbe.query.suffix(4)), [0x00, 0x21, 0x00, 0x01])
    }

    func testHTMLTitle() {
        XCTAssertEqual(HTTPProbe.extractTitle("<html><head><TITLE>\n Router &amp; Login </TITLE>"), "Router & Login")
        XCTAssertNil(HTTPProbe.extractTitle("<html></html>"))
    }

    func testLinkSchemes() {
        XCTAssertEqual(LinkScheme.http.url(host: "10.0.0.1", port: 80, defaultPort: 80)?.absoluteString, "http://10.0.0.1")
        XCTAssertEqual(LinkScheme.https.url(host: "10.0.0.1", port: 8443, defaultPort: 443)?.absoluteString, "https://10.0.0.1:8443")
        XCTAssertEqual(LinkScheme.rdp.url(host: "10.0.0.1", port: 3389, defaultPort: 3389)?.absoluteString, "rdp://10.0.0.1")
    }

    func testClassifier() {
        var phone = DiscoveredDevice(ip: 1)
        phone.mac = "02:00:5e:00:53:20"
        phone.addPort(62078)
        XCTAssertEqual(DeviceClassifier.classify(phone), .phone)

        var printer = DiscoveredDevice(ip: 2)
        printer.vendor = "KYOCERA Document Solutions"
        printer.addPort(9100); printer.addPort(631)
        XCTAssertEqual(DeviceClassifier.classify(printer), .printer)

        var windows = DiscoveredDevice(ip: 3)
        windows.netbiosName = "DESKTOP-ABC123"
        windows.ttl = 128
        windows.addPort(3389); windows.addPort(445); windows.addPort(135)
        XCTAssertEqual(DeviceClassifier.classify(windows), .desktop)

        var gateway = DiscoveredDevice(ip: 4)
        gateway.isGateway = true
        XCTAssertEqual(DeviceClassifier.classify(gateway), .router)

        var tv = DiscoveredDevice(ip: 5)
        tv.bonjourServices = [BonjourService(instance: "Living Room", type: "_googlecast._tcp", port: 8009, txt: ["md": "Chromecast"])]
        tv.model = "Chromecast"
        XCTAssertEqual(DeviceClassifier.classify(tv), .tv)
    }
}
