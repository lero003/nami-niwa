import Foundation
import Testing
@testable import GardenCore

private let start = Date(timeIntervalSince1970: 1_790_000_000)
private func add(_ h: inout History, _ seconds: Double, _ value: Int = -60,
                 noise: Int = -90, channel: String = "ch 1") {
    h.append(Reading(signal: value, noise: noise, channel: channel)!,
             at: start.addingTimeInterval(seconds))
}

@Test func countersRetainSmallDeltasAcrossBoundaries() throws {
    let a = Counters(rx: 1 << 32 - 2, tx: 1 << 54, packetsIn: 4, packetsOut: 2,
                     errorsIn: 8, errorsOut: 7, drops: 1)
    let b = Counters(rx: 1 << 32 + 1, tx: (1 << 54) + 1, packetsIn: 14, packetsOut: 4,
                     errorsIn: 9, errorsOut: 10, drops: 3)
    let f = try #require(b.change(since: a, interval: 0.25))
    #expect(f.rx == 12 && f.tx == 4)
    #expect(f.packetsIn == 40 && f.packetsOut == 8)
    #expect(f.errorsIn == 1 && f.errorsOut == 3 && f.drops == 2 && f.fault)
    #expect(a.change(since: b, interval: 1) == nil)
    #expect(b.change(since: a, interval: 0) == nil)
    #expect(Link(counters: b).flow(since: Link(), interval: 1) == nil)
}

@Test func timingCountsStallsButExcludesPause() throws {
    var h = History(cadence: .live)
    add(&h, 0)
    add(&h, 0.25, -62)
    add(&h, 1, -65)
    add(&h, 1.25, -65)
    let t = try #require(h.timing)
    #expect(t.missed == 2)
    #expect(t.transitionsPerSecond == 0.8)
    #expect(t.unchanged == 0.25)
    h.interrupt()
    add(&h, 3)
    #expect(h.timing == nil)
    add(&h, 3.25)
    #expect(h.timing?.missed == 0)
    #expect(h.timing?.meanInterval == 0.25)
}

@Test func smallExcursionAndRepeatedShiftsHaveDifferentGlow() throws {
    var h = History(cadence: .live)
    for i in 0...80 { add(&h, Double(i)/4) }
    var repeated = h
    for i in 81...88 {
        add(&h, Double(i)/4, i == 87 ? -59 : -60)
        add(&repeated, Double(i)/4, i % 2 == 0 ? -59 : -60)
    }
    let one = try #require(h.variation)
    let many = try #require(repeated.variation)
    #expect(one.recent.transitions == 2 && one.recent.mad == 0)
    #expect(many.recent.transitions == 7 && many.recent.mad == 0.5)
    #expect(many.recent.median == -59.5)
    #expect(one.glow < 0.1 && many.glow > one.glow)
    #expect(h.ripples(.high).count == 2)
}

@Test(arguments: History.Cadence.allCases)
func comparisonUsesSecondsAndIgnoresMark(_ cadence: History.Cadence) throws {
    var h = History(cadence: cadence)
    let n = cadence.rawValue * 10
    for i in -n-1...n where i != -3 {
        add(&h, Double(i)/Double(cadence.rawValue), i < -n || i == 0 ? -100 : i < 0 ? -53 : -50)
        if i == 0 { h.mark() }
    }
    let mark = try #require(h.samples.first { $0.marked })
    #expect(h.comparison(at: mark)?.signal == 3)
}

@Test func changingCadenceOrPausingBreaksComparison() throws {
    for paused in [true, false] {
        var h = History(cadence: .live)
        for i in 0...40 { add(&h, Double(i)/4) }
        h.mark()
        let mark = try #require(h.samples.last)
        if paused { h.interrupt() } else { h.setCadence(.rapid) }
        for i in 1...10*h.cadence.rawValue { add(&h, 10 + Double(i)*h.cadence.seconds, -55) }
        #expect(h.comparison(at: mark) == nil)
        #expect(h.timeline.marks == [mark.date])
        #expect(h.samples[41].signalStep == nil)
        add(&h, 21, channel: "ch 6")
        #expect(h.timeline.marks.isEmpty && h.samples.count == 1)
    }
}

@Test func timelinePreservesOnlyMeasuredSecondsAndRecentMarks() throws {
    var h = History()
    for i in 0...1800 where i != 1501 {
        add(&h, Double(i))
        if i == 0 || i == 1500 { h.mark() }
        if i == 1500 { add(&h, 1500.5, -56, noise: 0) }
    }
    #expect(h.samples.count == 121 && !h.samples.contains(where: \.marked))
    #expect(h.timeline.seconds.count == 1799)
    #expect(h.timeline.marks == [start.addingTimeInterval(1500)])
    let s = try #require(h.timeline.seconds.first { !$0.marks.isEmpty })
    #expect(s.signal.mean == -58 && s.signal.minimum == -60 && s.signal.maximum == -56)
    #expect(s.signal.count == 2 && s.noise.count == 1 && s.snr.count == 1)
    #expect(!h.timeline.seconds.contains { $0.id == s.id + 1 })
    let lines = h.timeline.csv(isDemo: false).split(separator: "\n")
    #expect(lines.count == 1800 && lines[1500].contains(",2,-58.0,-60,-56,1,"))
}

@Test func trialPromptsKeepPreparationSeparate() {
    #expect(TrialOrder.stillStill.prompt(at: 14).action == "静止")
    #expect(TrialOrder.walkStill.prompt(at: 0).action == "歩行")
    #expect(TrialOrder.walkStill.prompt(at: 10).remaining == 4)
    #expect(TrialOrder.walkStill.prompt(at: 14).action == "静止")
    #expect(TrialOrder.stillWalk.prompt(at: 23).remaining == 1)
}

@Test func communicationEffectsAreIndependentAndLeaveDataIntact() {
    var h = History.demo(until: start, length: 18)
    let raw = h.csv(isDemo: true), aggregate = h.timeline.csv(isDemo: true)
    let disabled = h.networkLight(packets: false, errors: false, reduceMotion: false)
    #expect(disabled.packets == 0 && disabled.faultAge == nil)
    #expect(h.networkLight(packets: true, errors: true, reduceMotion: true) == disabled)
    let streaks = h.networkLight(packets: true, errors: false, reduceMotion: false)
    #expect(streaks.packets > 0 && streaks.faultAge == nil)
    let sparks = h.networkLight(packets: false, errors: true, reduceMotion: false)
    #expect(sparks.packets == 0 && sparks.faultAge == 0)
    #expect(raw == h.csv(isDemo: true) && aggregate == h.timeline.csv(isDemo: true))
    h.interrupt()
    h.append(.demo(27), at: start.addingTimeInterval(1))
    #expect(h.samples.last?.flow == nil)
    #expect(h.networkLight(packets: true, errors: true, reduceMotion: false) == disabled)
}

@Test func timingAllowsJitterWithoutMissedSamples() {
    var h = History(cadence: .rapid)
    for t in [0.0, 0.08, 0.10, 0.15] { add(&h, t) }
    #expect(h.timing?.missed == 0)
}
