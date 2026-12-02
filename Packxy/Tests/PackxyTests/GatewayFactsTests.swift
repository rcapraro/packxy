import Testing
@testable import Packxy

struct GatewayFactsTests {
    @Test func extractsSplitRoutesAndNameservers() {
        let log = """
        INFO:   Connected to gateway.
        INFO:   Registering route 10.0.0.0/255.0.0.0 via 10.212.134.1
        INFO:   Registering route 192.168.0.0/255.255.255.0 via 10.212.134.1
        INFO:   Registering route 10.0.0.0/255.0.0.0 via 10.212.134.1
        INFO:   Got addresses: [10.211.0.42], ns [10.0.0.1, 10.0.0.2]
        INFO:   Tunnel is up and running.
        """
        let facts = OpenfortivpnDriver.parseGatewayFacts(from: log)
        #expect(facts.splitRoutes == ["10.0.0.0/8", "192.168.0.0/24"])
        #expect(facts.dnsServers == ["10.0.0.1", "10.0.0.2"])
    }

    @Test func fullTunnelGatewayPushesNoRoutes() {
        let log = "INFO:   Got addresses: [10.211.0.42], ns [10.0.0.1]\n"
        let facts = OpenfortivpnDriver.parseGatewayFacts(from: log)
        #expect(facts.splitRoutes.isEmpty)
        #expect(facts.dnsServers == ["10.0.0.1"])
    }

    @Test func skipsRoutesWithNonContiguousMasks() {
        let log = "INFO:   Registering route 10.0.0.0/255.0.255.0 via 10.212.134.1\n"
        #expect(OpenfortivpnDriver.parseGatewayFacts(from: log).splitRoutes.isEmpty)
    }

    @Test func latestNegotiationWinsForNameservers() {
        let log = """
        INFO:   Got addresses: [10.211.0.42], ns [10.0.0.1, 10.0.0.2]
        INFO:   Got addresses: [10.211.0.43], ns [10.9.9.9]
        """
        #expect(OpenfortivpnDriver.parseGatewayFacts(from: log).dnsServers == ["10.9.9.9"])
    }

    @Test func emptyLogYieldsNoFacts() {
        #expect(OpenfortivpnDriver.parseGatewayFacts(from: "") == GatewayFacts())
        #expect(OpenfortivpnDriver.parseGatewayFacts(from: "INFO:   Got addresses: [10.0.0.5], ns []") == GatewayFacts())
    }
}
