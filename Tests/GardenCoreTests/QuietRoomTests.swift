import Foundation
import GardenCore
import Testing

private let origin = Date(timeIntervalSince1970: 1_800_000_000)
private func reading(_ signal: Int) -> Reading {
    Reading(signal: signal, noise: -95, channel: "ch 1")!
}

@Test func breathingNeverLaunchesANoiseWaveOrCrossesABreak() {
    var h = History(cadence: .live)
    h.append(reading(-60), at: origin)
    #expect(h.linkWidth(.high) == 0.5)
    h.append(reading(-59), at: origin.addingTimeInterval(0.25))
    #expect(h.linkWidth(.standard) == 0.5)
    #expect(h.linkWidth(.maximum) > h.linkWidth(.high) && h.linkWidth(.high) > 0.5)
    h.append(reading(-61), at: origin.addingTimeInterval(0.5))
    #expect(h.linkWidth(.high) < 0.5)
    #expect(h.ripples(.maximum, noiseOnly: true).isEmpty)
    h.interrupt()
    h.append(reading(-42), at: origin.addingTimeInterval(0.75))
    #expect(h.linkWidth(.high) == 0.5)
    h.append(reading(-42), at: origin.addingTimeInterval(1))
    #expect(h.linkWidth(.high) == 0.5)
}

@Test func onlyRepeatedVariationLightsTheHalo() throws {
    var h = History(cadence: .live)
    for i in 0...96 {
        let change = i == 90 || i >= 94 && i.isMultiple(of: 2)
        h.append(reading(change ? -58 : -60), at: origin.addingTimeInterval(Double(i)/4))
        if i == 92 {
            let single = try #require(h.variation)
            #expect(single.glow > 0 && single.linkGlow == 0)
        }
    }
    let sustained = try #require(h.variation)
    #expect(sustained.linkGlow > 0)
}

@Test func cursorDistinguishesLiveAndMissingSamples() {
    var h = History(cadence: .live)
    for t in [0, 0.25, 3, 3.25] {
        h.append(reading(-60), at: origin.addingTimeInterval(t))
    }
    #expect(h.selected(at: nil)?.date == origin.addingTimeInterval(3.25))
    for t in [-0.01, 0.26, 2.99, 3.26] {
        #expect(h.selected(at: origin.addingTimeInterval(t)) == nil)
    }
    #expect(h.selected(at: origin.addingTimeInterval(3))?.followsGap == true)
    #expect(h.selected(at: origin.addingTimeInterval(0.2))?.date == origin.addingTimeInterval(0.25))
}

@Test func sparseComparisonsAndButtonTimestamp() throws {
    var h = History(cadence: .live)
    for i in 0...80 where i >= 40 || i.isMultiple(of: 2) {
        h.append(reading(-61), at: origin.addingTimeInterval(Double(i)/4))
        if i == 40 { h.mark(at: origin.addingTimeInterval(10.125)) }
    }
    let bookmarked = h.samples.first { $0.marked }
    let mark = try #require(bookmarked)
    let result = try #require(h.comparison(at: mark))
    #expect(result.isSparse && result.before.count == 20 && result.before.actualHz == 2)
    #expect(result.before.coverage == 0.5 && result.after.coverage == 1)
    let csv = h.csv(isDemo: true)
    #expect(csv.contains("10.125Z"))
    let trace = try SiteTrace(csv: csv)
    #expect(trace.marks == [mark.date])
    let pair = try SiteComparison(trace, SiteTrace(csv: SiteTrace.exampleCSV(second: false)))
    #expect(pair.reference == 10..<20 && pair.commonCount == 10)
    #expect(pair.a.density[0]?.isSparse == true && pair.a.values[0] == -61)
    let fields = pair.csv().split(separator: "\n")[1].split(separator: ",", omittingEmptySubsequences: false)
    #expect(fields[6].isEmpty && fields[10].isEmpty)
}
