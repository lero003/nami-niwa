import Foundation
import Testing
@testable import GardenCore

private let origin = Date(timeIntervalSince1970: 1_790_000_000)
private func append(_ history: inout History, _ tick: Int, _ signal: Int, channel: String = "ch 1") {
    let link = Link(rate: 144, power: 45, width: 20, phy: "802.11n",
                    counters: totals(UInt64(tick * 200), UInt64(tick * 50)))
    history.append(Reading(signal: signal, noise: -95, channel: channel, link: link)!,
                   at: origin.addingTimeInterval(Double(tick) / 4))
}

@Test func shortWindowIsSeparateFromBaseline() {
    var h = History(cadence: .live)
    for t in 0...87 { append(&h,t,t <= 80 ? -65 : (t.isMultiple(of: 2) ? -60 : -64)) }
    #expect(h.variation == nil)
    append(&h,88,-60)
    let v = h.variation!
    #expect(v.reference.mean == -65)
    #expect(v.reference.deviation == 0)
    #expect(v.recent.count == 8)
    #expect(v.recent.deviation == 2)
    #expect(v.shift == 3)
    #expect(v.glow > 0 && v.glow <= 1)
    #expect(v.recent.traffic == 1000)
}

@Test func quietRoomAndPauseDoNotLightUp() {
    var h = History(cadence: .live)
    for t in 0...88 { append(&h,t,-58) }
    #expect(h.variation?.glow == 0)
    append(&h,95,-78)
    #expect(h.variation == nil)
}

@Test func experimentExcludesPreparationAndWaitsForCompletion() {
    var h = History(cadence: .live)
    var trial = Trial.running(start: origin, elapsed: 0)
    for t in 0...96 {
        append(&h,t,t <= 40 ? -65 : t <= 56 ? -30 : (t.isMultiple(of: 2) ? -60 : -64))
        trial.advance(in: h)
        if t == 95 { #expect(trial.active) }
    }
    guard case let .finished(first, second) = trial else {
        Issue.record("Expected a completed trial")
        return
    }
    #expect(first.mean == -65)
    #expect(first.count == 40)
    #expect(second.count == 40)
    #expect(second.mean == -62)
    #expect(second.deviation == 2)
    #expect(second.traffic == 1000)
}

@Test func changedChannelAndGapInterruptTrial() {
    for changeChannel in [true, false] {
        var h = History(cadence: .live)
        var trial = Trial.running(start: origin, elapsed: 0)
        append(&h,0,-62)
        append(&h,changeChannel ? 1 : 20,-62,channel: changeChannel ? "ch 2" : "ch 1")
        trial.advance(in: h)
        #expect(trial == .interrupted)
    }
}

@Test func countersAndLinkMetadataHandleMissingValues() {
    let base = Link(counters: totals(4999, 10))
    let reset = Link(rate: .nan, power: -1, counters: totals(1, 20))
    #expect(reset.rate == nil)
    #expect(reset.power == nil)
    #expect(reset.bytesPerSecond(since: base, interval: 1) == nil)
    #expect(base.bytesPerSecond(since: reset, interval: 0) == nil)
    #expect(Link().bytesPerSecond(since: base, interval: 1) == nil)
    var h = History(cadence: .live)
    append(&h,0,-62)
    append(&h,1,-62)
    let csv = h.csv(isDemo: false)
    #expect(csv.contains("tx_rate_Mbps,tx_power_mW,width_MHz,phy,wifi_bytes_per_s"))
    #expect(csv.contains("144.0,45,20,802.11n,1000.0"))
}

private func totals(_ rx: UInt64, _ tx: UInt64) -> Counters {
    Counters(rx: rx, tx: tx, packetsIn: 0, packetsOut: 0, errorsIn: 0, errorsOut: 0, drops: 0)
}
