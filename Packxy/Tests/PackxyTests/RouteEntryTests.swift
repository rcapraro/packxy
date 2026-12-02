import Testing
@testable import Packxy

// Fixtures are verbatim `route -n get` answers from macOS.
struct RouteEntryTests {
    private let lanRoute = """
           route to: 10.2.3.200
        destination: 10.2.0.0
               mask: 255.255.252.0
          interface: en7
              flags: <UP,DONE,CLONING,STATIC>
         recvpipe  sendpipe  ssthresh  rtt,msec    rttvar  hopcount      mtu     expire
               0         0         0         0         0         0      1500     -6325
        """

    private let arpEntry = """
           route to: 10.2.0.1
        destination: 10.2.0.1
          interface: en7
              flags: <UP,HOST,DONE,LLINFO,WASCLONED,IFSCOPE,IFREF>
        """

    private let defaultRoute = """
           route to: 203.0.113.7
        destination: default
               mask: default
            gateway: 10.2.3.254
          interface: en7
              flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>
        """

    private let loopbackHost = """
           route to: 127.0.0.1
        destination: 127.0.0.1
          interface: lo0
              flags: <UP,HOST,DONE,LOCAL>
        """

    @Test func parsesANetworkRoute() throws {
        let entry = try #require(NetworkConfig.parseRouteGet(lanRoute))
        #expect(entry.destination == "10.2.0.0")
        #expect(entry.mask == "255.255.252.0")
        #expect(entry.interface == "en7")
        #expect(entry.flags == ["UP", "DONE", "CLONING", "STATIC"])
        #expect(entry.cidr == "10.2.0.0/22")
        #expect(!entry.isDefault)
        #expect(!entry.isARPCache)
    }

    @Test func anARPEntryIsAFlushableHostRoute() throws {
        let entry = try #require(NetworkConfig.parseRouteGet(arpEntry))
        #expect(entry.mask == nil)
        #expect(entry.cidr == "10.2.0.1/32")
        #expect(entry.isARPCache)
    }

    @Test func aStaticHostRouteIsNotFlushable() throws {
        let entry = try #require(NetworkConfig.parseRouteGet(loopbackHost))
        #expect(entry.cidr == "127.0.0.1/32")
        #expect(!entry.isARPCache)
        #expect(!NetworkConfig.flushARPEntry(entry))
    }

    @Test func recognisesTheDefaultRoute() throws {
        let entry = try #require(NetworkConfig.parseRouteGet(defaultRoute))
        #expect(entry.isDefault)
        #expect(entry.cidr == "0.0.0.0/0")
    }

    @Test func rejectsAnAnswerWithoutDestinationOrInterface() {
        #expect(NetworkConfig.parseRouteGet("") == nil)
        #expect(NetworkConfig.parseRouteGet("route: writing to routing socket: not in table") == nil)
        #expect(NetworkConfig.parseRouteGet("destination: 10.0.0.0\n") == nil)
    }
}
