import Testing
@testable import Packxy

@MainActor
struct ShadowedRouteWarningTests {
    @Test func rangeOwnedByTheLANPointsAtSlash32Entries() {
        let message = ConnectionManager.shadowedRouteWarning("192.168.0.0/24", label: "route", owner: "en0")
        #expect(message.hasPrefix("Route 192.168.0.0/24 already exists via en0"))
        #expect(message.contains("/32 entries"))
        #expect(!message.contains("arp"))
    }

    @Test func blockedHostRoutePointsAtTheARPCache() {
        let message = ConnectionManager.shadowedRouteWarning("192.168.0.240/32", label: "route", owner: "en0")
        #expect(message.contains("sudo arp -d 192.168.0.240`"))
        #expect(!message.contains("/32 entries"))
    }
}

struct ExistingRouteTests {
    private let lan = RouteEntry(destination: "192.168.0.0", mask: "255.255.255.0", interface: "en0",
                                 flags: ["UP", "DONE", "CLONING", "STATIC"])
    private let vmBridge = RouteEntry(destination: "10.0.0.0", mask: "255.255.255.0", interface: "bridge100",
                                      flags: ["UP", "DONE", "CLONING"])
    private let tunnel = RouteEntry(destination: "10.0.0.0", mask: "255.0.0.0", interface: "ppp0",
                                    flags: ["UP", "DONE", "STATIC"])

    @Test func findsTheExactPrefixAtTheStartOfTheRange() {
        let found = NetworkConfig.existingRoute(exactly: "192.168.0.0/24") { _ in lan }
        #expect(found == lan)
    }

    @Test func looksAtTheEndWhenAMoreSpecificRouteHidesTheStart() {
        let found = NetworkConfig.existingRoute(exactly: "10.0.0.0/8") { address in
            address == "10.0.0.0" ? vmBridge : tunnel
        }
        #expect(found == tunnel)
    }

    @Test func givesUpWhenBothEndsAreHidden() {
        #expect(NetworkConfig.existingRoute(exactly: "10.0.0.0/8") { _ in vmBridge } == nil)
        #expect(NetworkConfig.existingRoute(exactly: "10.0.0.0/8") { _ in nil } == nil)
    }

    @Test func matchesANonCanonicalConfiguredCIDR() {
        #expect(NetworkConfig.existingRoute(exactly: "192.168.0.17/24") { _ in lan } == lan)
    }

    @Test func asksForTheFirstAndLastAddresses() {
        var asked: [String] = []
        _ = NetworkConfig.existingRoute(exactly: "192.168.0.0/24") { address in
            asked.append(address)
            return nil
        }
        #expect(asked == ["192.168.0.0", "192.168.0.255"])
    }
}
