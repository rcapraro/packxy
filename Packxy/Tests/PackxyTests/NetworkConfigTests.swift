import Testing
@testable import Packxy

struct CIDRMathTests {
    @Test(arguments: [
        ("10.0.0.1", UInt32(0x0A00_0001)),
        ("192.168.0.240", UInt32(0xC0A8_00F0)),
        ("255.255.255.255", UInt32.max),
        ("0.0.0.0", UInt32(0)),
    ])
    func parsesDottedQuads(_ input: String, _ expected: UInt32) {
        #expect(NetworkConfig.parseIPv4(input) == expected)
    }

    @Test(arguments: ["", "10.0.0", "10.0.0.0.1", "256.0.0.1", "10.0.0.x", "10..0.1", "-1.0.0.1"])
    func rejectsMalformedAddresses(_ input: String) {
        #expect(NetworkConfig.parseIPv4(input) == nil)
    }

    @Test(arguments: [
        ("255.255.255.255", 32),
        ("255.255.255.128", 25),
        ("255.255.255.0", 24),
        ("255.0.0.0", 8),
        ("0.0.0.0", 0),
    ])
    func convertsContiguousMasks(_ mask: String, _ prefix: Int) {
        #expect(NetworkConfig.maskToPrefix(mask) == prefix)
    }

    @Test(arguments: ["255.0.255.0", "0.255.255.255", "255.255.255.1", "not-a-mask"])
    func rejectsNonContiguousMasks(_ mask: String) {
        #expect(NetworkConfig.maskToPrefix(mask) == nil)
    }

    @Test(arguments: [
        ("10.0.0.0/8", "10.4.0.9", true),
        ("10.0.0.0/8", "11.0.0.1", false),
        ("10.1.2.3/8", "10.200.0.1", true),
        ("192.168.0.0/24", "192.168.0.240", true),
        ("192.168.0.0/24", "192.168.1.1", false),
        ("192.168.0.240/32", "192.168.0.240", true),
        ("192.168.0.240/32", "192.168.0.241", false),
        ("0.0.0.0/0", "203.0.113.7", true),
        ("10.0.0.0/33", "10.0.0.1", false),
        ("10.0.0.0", "10.0.0.1", false),
        ("10.0.0.0/8", "not-an-ip", false),
    ])
    func cidrContainment(_ cidr: String, _ ip: String, _ expected: Bool) {
        #expect(NetworkConfig.cidrContains(cidr, ip: ip) == expected)
    }

    @Test func coveringCIDRNamesTheFirstMatchInOrder() {
        let cidrs = ["10.0.0.0/8", "192.168.0.0/24", "192.168.0.240/32"]
        #expect(NetworkConfig.coveringCIDR("192.168.0.240", cidrs: cidrs) == "192.168.0.0/24")
        #expect(NetworkConfig.coveringCIDR("10.4.0.9", cidrs: cidrs) == "10.0.0.0/8")
        #expect(NetworkConfig.coveringCIDR("172.16.0.1", cidrs: cidrs) == nil)
        #expect(NetworkConfig.routesCover("10.4.0.9", cidrs: cidrs))
        #expect(!NetworkConfig.routesCover("10.4.0.9", cidrs: []))
    }

    @Test(arguments: [
        ("10.4.0.9", true),
        ("172.16.0.1", true),
        ("172.31.255.255", true),
        ("172.32.0.1", false),
        ("192.168.5.5", true),
        ("100.64.0.1", false),
        ("8.8.8.8", false),
    ])
    func recognisesRFC1918(_ ip: String, _ expected: Bool) {
        #expect(NetworkConfig.isPrivateIPv4(ip) == expected)
    }

    @Test func suggestsTheEnclosingSlash24OnlyForPrivateAddresses() {
        #expect(NetworkConfig.suggestedCIDR(for: "192.168.0.240") == "192.168.0.0/24")
        #expect(NetworkConfig.suggestedCIDR(for: "10.4.0.9") == "10.4.0.0/24")
        #expect(NetworkConfig.suggestedCIDR(for: "203.0.113.7") == nil)
        #expect(NetworkConfig.suggestedCIDR(for: "garbage") == nil)
    }

    @Test(arguments: [
        ("10.1.2.3/8", "10.0.0.0/8"),
        ("192.168.0.17/24", "192.168.0.0/24"),
        ("192.168.0.240/32", "192.168.0.240/32"),
        ("8.8.8.8/0", "0.0.0.0/0"),
    ])
    func canonicalisesCIDRs(_ input: String, _ expected: String) {
        #expect(NetworkConfig.canonicalCIDR(input) == expected)
    }

    @Test(arguments: ["10.0.0.0", "10.0.0.0/33", "300.0.0.0/8", "10.0.0.0/x"])
    func rejectsMalformedCIDRs(_ input: String) {
        #expect(NetworkConfig.canonicalCIDR(input) == nil)
        #expect(NetworkConfig.bounds(of: input) == nil)
    }

    @Test func boundsSpanTheWholeRange() throws {
        let lan = try #require(NetworkConfig.bounds(of: "192.168.0.17/24"))
        #expect(lan.first == "192.168.0.0")
        #expect(lan.last == "192.168.0.255")
        let host = try #require(NetworkConfig.bounds(of: "192.168.0.240/32"))
        #expect(host.first == "192.168.0.240")
        #expect(host.last == "192.168.0.240")
        let all = try #require(NetworkConfig.bounds(of: "0.0.0.0/0"))
        #expect(all.first == "0.0.0.0")
        #expect(all.last == "255.255.255.255")
    }

    @Test(arguments: [
        ("10.0.0.0/8", true),
        ("192.168.0.0/24", true),
        ("192.168.0.240/32", true),
        ("10.0.0.0/7", false),
        ("128.0.0.0/1", false),
        ("0.0.0.0/0", false),
        ("10.0.0.0", false),
    ])
    func refusesGatewayRoutesBroaderThanSlash8(_ cidr: String, _ expected: Bool) {
        #expect(NetworkConfig.isAcceptableGatewayRoute(cidr) == expected)
    }
}

struct VMNATTests {
    @Test(arguments: ["192.168.64.0/24", "10.0.0.0/8", "0.0.0.0/0", "192.168.0.240/32"])
    func acceptsIPv4CIDRs(_ input: String) {
        #expect(NetworkConfig.isValidCIDR(input))
    }

    @Test(arguments: [
        "", "192.168.64.0", "192.168.64.0/", "192.168.64.0/33", "192.168.64.0/-1",
        "192.168.64.0/+8", "300.0.0.0/8", "10.0.0/8", "+10.0.0.0/8", "10.0.0.0/8/8",
        "10.0.0.0/8 }", "any", "192.168.64.0/24\npass all", "١٠.0.0.0/8",
    ])
    func rejectsAnythingElse(_ input: String) {
        #expect(!NetworkConfig.isValidCIDR(input))
    }

    @Test func natRuleTranslatesEverySourceBehindTheInterfaceAddress() {
        #expect(NetworkConfig.natRule(sources: ["192.168.64.0/24", "192.168.65.0/24"])
            == "nat on ppp0 inet from { 192.168.64.0/24, 192.168.65.0/24 } to any -> (ppp0)\n")
    }

    @Test func recognisesSudoRefusals() {
        #expect(NetworkConfig.isSudoRefusal("sudo: a password is required"))
        #expect(NetworkConfig.isSudoRefusal(
            "Sorry, user jdoe is not allowed to execute '/sbin/pfctl -E' as root on mac."))
        #expect(!NetworkConfig.isSudoRefusal("pfctl: Syntax error in config file"))
    }
}

// Read-only queries against the running kernel and resolver, limited
// to loopback so they hold on any Mac, connected or not.
struct SystemQueryTests {
    @Test func loopbackTrafficLeavesViaLo0() {
        #expect(NetworkConfig.routeInterface(for: "127.0.0.1") == "lo0")
    }

    @Test func readsTheLoopbackHostRoute() throws {
        let entry = try #require(NetworkConfig.routeEntry(for: "127.0.0.1"))
        #expect(entry.cidr == "127.0.0.1/32")
        #expect(!entry.isARPCache)
    }

    @Test func findsTheExactLoopbackNetworkRoute() {
        #expect(NetworkConfig.existingRoute(exactly: "127.0.0.0/8")?.interface == "lo0")
    }

    @Test func emptyAddressHasNoRoute() {
        #expect(NetworkConfig.routeInterface(for: "") == nil)
    }

    @Test func readsTheLoopbackAddress() {
        #expect(NetworkConfig.interfaceIPv4("lo0") == "127.0.0.1")
        #expect(NetworkConfig.interfaceIPv4("nonexistent0") == nil)
    }

    @Test func loopbackIsNotPointToPoint() {
        #expect(NetworkConfig.peerIPv4("lo0") == nil)
    }

    @Test func resolvesThroughTheSystemResolver() {
        #expect(NetworkConfig.resolveIPv4("127.0.0.1") == ["127.0.0.1"])
        #expect(NetworkConfig.resolveIPv4("localhost").contains("127.0.0.1"))
    }
}
