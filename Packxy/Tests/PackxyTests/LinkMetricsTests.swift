import Foundation
import Testing
@testable import Packxy

struct LinkMetricsFormattingTests {
    @Test func missingValuesRenderAsPlaceholder() {
        #expect(LinkMetrics.rateParts(nil).value == LinkMetrics.unavailable)
        #expect(LinkMetrics.rateParts(nil).unit.isEmpty)
        #expect(LinkMetrics.rateText(nil) == LinkMetrics.unavailable)
        #expect(LinkMetrics.latencyText(nil) == LinkMetrics.unavailable)
    }

    @Test func ratesArePerSecondAndNeverNegative() {
        #expect(LinkMetrics.rateParts(1_200).unit.hasSuffix("/s"))
        #expect(LinkMetrics.rateText(-5) == LinkMetrics.rateText(0))
    }

    @Test(arguments: [
        (4.5, "4.5"),
        (9.94, "9.9"),
        (42.4, "42"),
        (149.6, "150"),
    ])
    func latencyKeepsADecimalOnlyBelowTenMilliseconds(_ ms: Double, _ figure: String) {
        let parts = LinkMetrics.latencyParts(ms)
        #expect(parts.value == figure)
        #expect(parts.unit == "ms")
    }

    @Test func latencyTextJoinsFigureAndUnit() {
        #expect(LinkMetrics.latencyText(12) == "12 ms")
    }

    @Test(arguments: [
        (59.9, ConnectionState.Indicator.ok),
        (60, .warn),
        (149.9, .warn),
        (150, .bad),
    ])
    func gradesLatency(_ ms: Double, _ expected: ConnectionState.Indicator) {
        #expect(LinkMetrics.latencyIndicator(ms) == expected)
    }

    @Test func nothingMeasuredIsNotGraded() {
        #expect(LinkMetrics.latencyIndicator(nil) == nil)
    }
}

struct InterfaceCounterDeltaTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 0)

    private func sample(_ inBytes: UInt32, _ outBytes: UInt32, after seconds: Double) -> InterfaceCounters.Sample {
        InterfaceCounters.Sample(inBytes: inBytes, outBytes: outBytes, at: t0.addingTimeInterval(seconds))
    }

    @Test func computesBytesSinceThePreviousSample() throws {
        let delta = try #require(sample(1_100, 550, after: 1).delta(from: sample(100, 50, after: 0)))
        #expect(delta.inBytes == 1_000)
        #expect(delta.outBytes == 500)
        #expect(delta.seconds == 1)
    }

    @Test func survivesThe32BitCounterWrap() throws {
        let delta = try #require(sample(100, 0, after: 1).delta(from: sample(UInt32.max - 99, 0, after: 0)))
        #expect(delta.inBytes == 200)
    }

    @Test func implausibleJumpIsDiscarded() {
        #expect(sample(200_000_000, 0, after: 1).delta(from: sample(0, 0, after: 0)) == nil)
    }

    @Test(arguments: [0.0, -1.0, 10.5])
    func unusableGapIsDiscarded(_ seconds: Double) {
        #expect(sample(10, 10, after: seconds).delta(from: sample(0, 0, after: 0)) == nil)
    }
}

@MainActor
struct LinkMetricsStoreTests {
    private func metrics(_ n: Int) -> LinkMetrics {
        LinkMetrics(downBytesPerSecond: Double(n), upBytesPerSecond: 0, latencyMilliseconds: nil,
                    sampledAt: Date(timeIntervalSinceReferenceDate: Double(n)))
    }

    @Test func keepsTheLastMinuteOfSamples() {
        let store = LinkMetricsStore()
        for n in 1...61 { store.append(metrics(n)) }
        #expect(store.history.count == 60)
        #expect(store.history.first == metrics(2))
        #expect(store.latest == metrics(61))
    }

    @Test func clearEmptiesTheHistory() {
        let store = LinkMetricsStore()
        store.append(metrics(1))
        store.clear()
        #expect(store.history.isEmpty)
        #expect(store.latest == nil)
    }
}
