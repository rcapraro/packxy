import Testing
@testable import Packxy

struct ReachabilityVerdictTests {
    private func route(_ cidr: String, via iface: String) -> RouteEntry {
        if cidr == "default" {
            return RouteEntry(destination: "default", mask: "default", interface: iface, flags: [])
        }
        let parts = cidr.split(separator: "/")
        let prefix = Int(parts[1])!
        let mask = prefix == 32 ? nil : NetworkConfig.formatIPv4(~UInt32(0) << (32 - prefix))
        return RouteEntry(destination: String(parts[0]), mask: mask, interface: iface, flags: [])
    }

    private let installed = ["10.0.0.0/8"]
    private let attempted = ["10.0.0.0/8", "192.168.0.0/24"]

    private func verdict(_ ip: String, _ route: RouteEntry?) -> Reachability.Verdict {
        Reachability.verdict(ip: ip, route: route, installed: installed, attempted: attempted)
    }

    @Test func coveredByOneOfOurRoutes() {
        #expect(verdict("10.4.0.9", route("10.0.0.0/8", via: "ppp0")) == .covered(cidr: "10.0.0.0/8"))
    }

    @Test func tunnelledThroughAnotherPpp0Route() {
        #expect(verdict("172.20.0.5", route("172.20.0.0/16", via: "ppp0")) == .tunnelled)
    }

    @Test func onlyAHijackedDefaultRouteReachesTheTunnel() {
        let v = verdict("172.20.0.5", route("default", via: "ppp0"))
        #expect(v == .defaultRouteOnTunnel)
        #expect(!v.isPass)
    }

    @Test func configuredRangeShadowedByTheLAN() {
        #expect(verdict("192.168.0.240", route("192.168.0.0/24", via: "en0"))
                == .shadowed(cidr: "192.168.0.0/24", egress: "en0"))
    }

    @Test func installedRangeOverriddenByAMoreSpecificRoute() {
        #expect(verdict("10.0.0.5", route("10.0.0.0/24", via: "bridge100"))
                == .shadowed(cidr: "10.0.0.0/8", egress: "bridge100"))
    }

    @Test func configuredRangeWithNoRouteAtAll() {
        #expect(verdict("10.4.0.9", nil) == .noRoute(cidr: "10.0.0.0/8"))
    }

    @Test func unconfiguredAddressTheLANAlreadyClaims() {
        #expect(verdict("172.16.5.5", route("172.16.5.0/24", via: "en0")) == .localClash(egress: "en0"))
    }

    @Test func unconfiguredAddressLeavingByTheDefaultRoute() {
        #expect(verdict("172.20.0.5", route("default", via: "en0")) == .uncovered(suggestion: "172.20.0.0/24"))
        #expect(verdict("172.20.0.5", nil) == .uncovered(suggestion: "172.20.0.0/24"))
    }

    @Test func publicAddressIsADNSProblem() {
        #expect(verdict("203.0.113.7", route("default", via: "en0")) == .publicAddress)
    }

    @Test func onlyTunnelledVerdictsPass() {
        #expect(Reachability.Verdict.covered(cidr: "10.0.0.0/8").isPass)
        #expect(Reachability.Verdict.tunnelled.isPass)
        #expect(!Reachability.Verdict.uncovered(suggestion: "172.20.0.0/24").isPass)
        #expect(!Reachability.Verdict.publicAddress.isPass)
    }
}

struct ReachabilityMessageTests {
    private let configured = ["10.0.0.0/8", "192.168.0.0/24"]

    private func message(_ ip: String, _ verdict: Reachability.Verdict) -> String {
        Reachability.message(host: "db.corp.local", ip: ip, verdict: verdict, configured: configured)
    }

    @Test func passesAreLabelled() {
        #expect(message("10.4.0.9", .covered(cidr: "10.0.0.0/8"))
                == "Reachability: db.corp.local → 10.4.0.9 covered by 10.0.0.0/8.")
        #expect(message("10.4.0.9", .tunnelled) == "Reachability: db.corp.local → 10.4.0.9 routed via ppp0.")
    }

    @Test func shadowedRangeSuggestsTheHostRoute() {
        let text = message("192.168.0.240", .shadowed(cidr: "192.168.0.0/24", egress: "en0"))
        #expect(text.hasPrefix("db.corp.local → 192.168.0.240 is inside 192.168.0.0/24 but leaves via en0"))
        #expect(text.hasSuffix("Add 192.168.0.240/32 in Settings → Split tunneling."))
    }

    @Test func shadowedHostRouteSuggestsNothingMore() {
        #expect(!message("192.168.0.240", .shadowed(cidr: "192.168.0.240/32", egress: "en0")).contains("Add "))
    }

    @Test func missingRouteBlamesTheLinkNotTheLAN() {
        let text = message("10.4.0.9", .noRoute(cidr: "10.0.0.0/8"))
        #expect(text.contains("no route"))
        #expect(!text.contains("local network"))
    }

    @Test func localClashSuggestsTheHostRouteNotItsSlash24() {
        let text = message("172.16.5.5", .localClash(egress: "en0"))
        #expect(text.contains("Add 172.16.5.5/32 rather than its /24"))
    }

    @Test func uncoveredListsEveryConfiguredRange() {
        #expect(message("172.20.0.5", .uncovered(suggestion: "172.20.0.0/24"))
                == "db.corp.local → 172.20.0.5 is not covered by VPN_ROUTES (10.0.0.0/8, 192.168.0.0/24). "
                + "Add 172.20.0.0/24 in Settings → Split tunneling.")
    }

    @Test func hijackedDefaultSuggestsARouteForPrivateAddressesOnly() {
        #expect(message("172.20.0.5", .defaultRouteOnTunnel).hasSuffix("Add 172.20.0.0/24 in Settings → Split tunneling."))
        #expect(!message("203.0.113.7", .defaultRouteOnTunnel).contains("Add "))
    }

    @Test func publicAddressPointsAtDNS() {
        #expect(message("203.0.113.7", .publicAddress).contains("VPN_DOMAINS"))
    }
}
