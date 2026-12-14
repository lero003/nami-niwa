import Foundation
import Testing
@testable import GardenCore

private let start = Date(timeIntervalSince1970: 1_790_000_000)
private func record(_ h: inout History, _ t: Double, noise: Int = -94, signal: Int = -60) {
    h.append(Reading(signal: signal, noise: noise, channel: "test")!, at: start.addingTimeInterval(t))
}

@Test func intervalAtWindowEdgeIsClippedEvenWithoutAGap() throws {
    var h = History(cadence: .slow)
    record(&h, 0)
    for i in 0...9 { record(&h, 1.8 + Double(i)) }
    let timing = try #require(h.timing)
    #expect(abs(timing.meanInterval - 1) < 0.0001)
    #expect(timing.missed == 0)
    #expect(timing.unchanged == 10)
}

@Test(arguments: History.Cadence.allCases)
func longStallNeverExtendsTimingBeyondTenSeconds(_ cadence: History.Cadence) throws {
    var h = History(cadence: cadence)
    record(&h, 0)
    record(&h, 3600)
    let timing = try #require(h.timing)
    #expect(timing.meanInterval == 10)
    #expect(timing.missed == 10*cadence.rawValue - 1)
    #expect(timing.unchanged == 0)
    h.interrupt()
    #expect(h.timing == nil && h.variation == nil)
    record(&h, 7210)
    #expect(h.timing == nil)
}

@Test func timelineBreakKeepsMarksButSeparatesMeans() throws {
    var h = History(cadence: .live)
    #expect(h.timeline.fiveMinutesAgo == nil)
    record(&h, 0.1)
    h.mark()
    h.interrupt()
    record(&h, 0.4, noise: 0, signal: -80)
    let row = try #require(h.timeline.seconds.first)
    #expect(row.followsGap && row.signal.mean == -80 && row.noise.count == 0)
    #expect(row.marks.count == 1)
    record(&h, 299)
    #expect(h.timeline.fiveMinutesAgo == nil)
    record(&h, 300)
    #expect(h.timeline.fiveMinutesAgo == row.id)
}

@Test func comparisonAndLiveShareAJitterThreshold() throws {
    var h = History(cadence: .rapid)
    for t in [0.0, 0.08, 0.1, 0.225, 0.351] { record(&h, t) }
    let trace = try SiteTrace(csv: h.csv(isDemo: true))
    #expect(trace.breaks == 1)
    #expect(trace.rows.map(\.gap) == h.samples.map(\.followsGap))
}

@Test func noiseWeightDistinguishesMissingAndQuietAndKeepsTheStrongestWave() throws {
    var h = History(cadence: .live)
    record(&h, 0, noise: -100)
    #expect(h.samples.last?.reading.noiseWeight == 0)
    record(&h, 0.25, noise: -90)
    record(&h, 0.5, noise: -89)
    let first = try #require(h.ripples(.high, noiseOnly: true).first)
    #expect(h.noiseResponse(.high) > first.strengthNow)
    record(&h, 0.75, noise: 0)
    #expect(h.samples.last?.reading.noiseWeight == nil && h.noiseResponse(.high) == 0)
}

@Test func coverageExcludesIntervalsWithoutCounters() throws {
    var history = History(cadence: .slow)
    for i in 0...4 {
        let r = i == 2 ? Reading(signal: -55, noise: -92, channel: Reading.demo(0).channel)! : Reading.demo(i)
        history.append(r, at: start.addingTimeInterval(Double(i)))
    }
    let stats = try #require(SignalStats(history.samples[...]))
    #expect(stats.trafficCoverage == 0.5)
    #expect(stats.traffic == 59_000)
}
