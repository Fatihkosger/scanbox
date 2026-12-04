import XCTest
@testable import Scanbox

final class TargetParserTests: XCTestCase {
    func testLastOctetRange() throws {
        let result = try TargetParser.parse("192.168.1.1-254")
        XCTAssertEqual(result.addresses.count, 254)
        XCTAssertEqual(IPv4.string(result.addresses.first!), "192.168.1.1")
        XCTAssertEqual(IPv4.string(result.addresses.last!), "192.168.1.254")
    }

    func testCIDRExcludesNetworkAndBroadcast() throws {
        let result = try TargetParser.parse("192.168.1.0/24")
        XCTAssertEqual(result.addresses.count, 254)
        XCTAssertEqual(IPv4.string(result.addresses.first!), "192.168.1.1")
        XCTAssertEqual(try TargetParser.parse("10.0.0.7/32").addresses.map(IPv4.string), ["10.0.0.7"])
        XCTAssertEqual(try TargetParser.parse("10.0.0.0/31").addresses.count, 2)
    }

    func testMultipleGroupsAreDeduplicated() throws {
        let result = try TargetParser.parse("192.168.1.1-254, 192.168.2.1-254, 192.168.1.10")
        XCTAssertEqual(result.addresses.count, 508)
        XCTAssertEqual(result.groups.count, 3)
    }

    func testFullRangeAndOctetRanges() throws {
        XCTAssertEqual(try TargetParser.parse("10.0.0.250-10.0.1.5").addresses.count, 12)
        XCTAssertEqual(try TargetParser.parse("10.0.1-3.1-10").addresses.count, 30)
        XCTAssertEqual(try TargetParser.parse("10.0.0.*").addresses.count, 254)
    }

    func testSeparators() throws {
        XCTAssertEqual(try TargetParser.parse("10.0.0.1;10.0.0.2\n10.0.0.3 10.0.0.4").addresses.count, 4)
    }

    func testInvalidInput() {
        XCTAssertThrowsError(try TargetParser.parse(""))
        XCTAssertThrowsError(try TargetParser.parse("192.168.1.300"))
        XCTAssertThrowsError(try TargetParser.parse("192.168.1.20-10"))
        XCTAssertThrowsError(try TargetParser.parse("192.168.1.0/33"))
        XCTAssertThrowsError(try TargetParser.parse("hello"))
        XCTAssertThrowsError(try TargetParser.parse("10.0.0.0/8")) // too many addresses
    }

    func testPortSpec() throws {
        XCTAssertEqual(try PortSpecParser.parse("22, 80,443"), [22, 80, 443])
        XCTAssertEqual(try PortSpecParser.parse("8000-8003,22").count, 5)
        XCTAssertEqual(try PortSpecParser.parse("all").count, 65535)
        XCTAssertThrowsError(try PortSpecParser.parse("0"))
        XCTAssertThrowsError(try PortSpecParser.parse("70000"))
        XCTAssertThrowsError(try PortSpecParser.parse("90-80"))
    }
}
