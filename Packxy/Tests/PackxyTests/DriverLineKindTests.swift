import Testing
@testable import Packxy

@MainActor
struct DriverLineKindTests {
    @Test(arguments: [
        ("ERROR:  Could not authenticate to gateway.", LogEntry.Kind.error),
        ("WARN:   Unknown authentication result: 3", .warn),
        ("WARN:   Unknown authentication result: 23", .warn),
        ("WARN:   Removing wrong route to vpn server...", .driver),
        ("WARN:   Unknown authentication result: 2", .driver),
        ("INFO:   Authenticated.", .driver),
    ])
    func classifiesOpenfortivpnLines(line: String, expected: LogEntry.Kind) {
        #expect(ConnectionManager.kind(forDriverLine: line) == expected)
    }
}
