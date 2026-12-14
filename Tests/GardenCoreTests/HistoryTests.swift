import Foundation
import Testing
@testable import GardenCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)
private func value(_ signal: Int = -55, _ noise: Int = -95, _ channel: String = "ch 1") -> Reading {
    Reading(signal: signal, noise: noise, channel: channel)!
}

@Test func validatesMeasurements() {
    #expect(Reading(signal: 0, noise: -99, channel: "") == nil)
    #expect(Reading(signal: -128, noise: -91, channel: "") == nil)
    #expect(value().snr == 40)
    #expect(value(-60, 0).noise == nil)
    #expect(value(-60, 0).snr == nil)
}

@Test func ignoresJitterAndDecays() {
    var h = History()
    h.append(value(), at: start)
    h.append(value(-56, -96), at: start.addingTimeInterval(1))
    #expect(h.samples.last?.change == 0)
    h.append(value(-56, -78), at: start.addingTimeInterval(2))
    #expect(h.samples.last?.change == 1)
    h.append(value(-56, -78), at: start.addingTimeInterval(3))
    #expect((0.6...0.8).contains(h.samples.last!.change))
}

@Test func rollingWindowExpiresMarksAndSeparatesChannels() {
    var h = History()
    h.mark()
    h.append(value(), at: start)
    h.mark()
    for i in 1...121 { h.append(value(), at: start.addingTimeInterval(Double(i))) }
    #expect(h.samples.count == 121)
    let hasMarks = h.samples.contains(where: \.marked)
    #expect(!hasMarks)
    h.append(value(-40, -85, "ch 2"), at: start.addingTimeInterval(122))
    #expect(h.samples.count == 1)
    #expect(h.samples.first?.change == 0)
    h.append(value(-42, -85, "ch 2"), at: start)
    #expect(h.samples.count == 1)
}

@Test func keepsGapWithoutFalseSpike() {
    var h = History()
    h.append(value(), at: start)
    h.mark()
    h.append(value(-70), at: start.addingTimeInterval(15))
    #expect(h.samples.first?.marked == true)
    #expect(h.samples.last?.followsGap == true)
    #expect(h.samples.last?.change == 0)
}

@Test func differenceExcludesMark() {
    var h = History()
    for i in 0..<10 { h.append(value(), at: start.addingTimeInterval(Double(i))) }
    h.append(value(-90, -75), at: start.addingTimeInterval(10))
    h.mark()
    let mark = h.samples.last!
    #expect(h.comparison(at: mark) == nil)
    for i in 11...20 { h.append(value(-57, -90), at: start.addingTimeInterval(Double(i))) }
    let delta = h.comparison(at: mark)
    #expect(delta?.signal == -2)
    #expect(delta?.noise == 5)
    #expect(delta?.snr == -7)
}

@Test func rejectsGapsAndMissingNoise() {
    for pause in [0, 10] {
        var h = History()
        for i in 0...20 {
            let offset = i > 10 ? pause : 0
            h.append(value(-55, i == 11 ? 0 : -95), at: start.addingTimeInterval(Double(i + offset)))
            if i == 10 { h.mark() }
        }
        let result = h.comparison(at: h.samples[10])
        #expect(result?.noise == nil)
        #expect(result?.snr == nil)
        if pause == 0 { #expect(result?.signal == 0) }
        else { #expect(result == nil) }
    }
}

@Test func exportsMarksAndSourceWithoutFillingMissingData() {
    var h = History()
    h.append(value(-53, 0), at: start)
    h.mark()
    let row = h.csv(isDemo: false).split(separator: "\n").last!
    #expect(row.hasPrefix("live,"))
    let stamp = row.split(separator: ",")[1]
    #expect(row.hasSuffix(",ch 1,-53,,,1,,,,,,,0,,,,,,,,1,\(stamp)"))
    let demo = History.demo(until: start)
    #expect(demo.samples.count == 121)
    #expect(demo.csv(isDemo: true).split(separator: "\n").dropFirst().allSatisfy { $0.hasPrefix("demo,") })
}

@Test func cursorDoesNotInventDataInsideGaps() {
    var h = History()
    h.append(value(), at: start)
    h.append(value(-60), at: start.addingTimeInterval(20))
    #expect(h.nearest(to: start.addingTimeInterval(5)) == nil)
    #expect(h.nearest(to: start.addingTimeInterval(19.7))?.reading.signal == -60)
}

@Test func oneDBStepRespondsInBothSensitiveModes() {
    for changed in [value(-56), value(-55, -94)] {
        var h = History(cadence: .live)
        h.append(value(), at: start)
        h.append(changed, at: start.addingTimeInterval(0.25))
        let sample = h.samples.last!
        #expect(sample.response(.standard) == 0)
        #expect((0.43...0.45).contains(sample.response(.high)))
        #expect((0.72...0.74).contains(sample.response(.maximum)))
        #expect(sample.reading == changed)
        h.append(changed, at: start.addingTimeInterval(0.75))
        #expect(h.samples.last!.response(.high) < sample.response(.high))
        h.append(value(), at: start.addingTimeInterval(1))
        #expect(h.samples.last!.response(.high) == sample.response(.high))
    }
}

@Test func noArtificialSurgeOnMissingReadingsOrChannelChanges() {
    var h = History(cadence: .live)
    for (time, reading) in [(0.0, value()), (0.25, value()), (0.5, value(-55, 0)),
                            (0.75, value()), (1, value(-75, -96, "ch 4")), (5, value(-40, -90, "ch 4"))] {
        h.append(reading, at: start.addingTimeInterval(time))
        #expect(h.samples.last!.response(.maximum) == 0)
    }
}

@Test func liveComparisonStillCoversTenSecondsPerSide() {
    var h = History(cadence: .live)
    for i in 0...80 {
        h.append(i <= 40 ? value() : value(-56, -92), at: start.addingTimeInterval(Double(i) / 4))
        if i == 40 { h.mark() }
        if i == 79 { #expect(h.comparison(at: h.samples[40]) == nil) }
    }
    let result = h.comparison(at: h.samples[40])
    #expect(result?.noise == 3)
    #expect(result?.snr == -4)
}

@Test func twoChangesLaunchIndependentRipples() {
    var h = History(cadence: .live)
    h.append(value(), at: start)
    h.append(value(-54, -98), at: start.addingTimeInterval(0.25))
    let waves = h.ripples(.high)
    #expect(waves.count == 2)
    #expect(waves[0].x < 0 && waves[0].depth > 0)
    #expect(waves[1].x > 0 && waves[1].depth < 0)
    #expect(waves[0].amplitude < waves[1].amplitude)
    #expect(h.ripples(.standard).count == 1)
    #expect(h.ripples(.maximum)[0].amplitude > waves[0].amplitude)
}

@Test func steadySignalDoesNotEmitRepeatedPulses() {
    var h = History(cadence: .live)
    h.append(value(), at: start)
    h.append(value(-56), at: start.addingTimeInterval(0.25))
    h.append(value(-56), at: start.addingTimeInterval(0.50))
    #expect(h.ripples(.high).map(\.age) == [0.25])
    #expect(h.ripples(.high)[0].depth < 0)
    h.append(value(-56), at: start.addingTimeInterval(2.25))
    #expect(h.ripples(.high).isEmpty)
}

@Test func missingNoiseAndChannelChangesDoNotLaunchWaves() {
    var h = History(cadence: .live)
    h.append(value(), at: start)
    h.append(value(-55, 0), at: start.addingTimeInterval(0.25))
    h.append(value(), at: start.addingTimeInterval(0.5))
    #expect(h.ripples(.maximum).isEmpty)
    h.append(value(-55, -93), at: start.addingTimeInterval(0.75))
    #expect(h.ripples(.high).first?.depth ?? 0 > 0)
    h.append(value(-40, -88, "ch 2"), at: start.addingTimeInterval(1))
    #expect(h.ripples(.maximum).isEmpty)
    h.append(value(-60, -75, "ch 2"), at: start.addingTimeInterval(6))
    #expect(h.ripples(.maximum).isEmpty)
}

@Test func rapidChangesKeepBoundedNewestPulses() {
    var h = History(cadence: .live)
    for i in 0...30 {
        h.append(value(-50 - i, -93 + i), at: start.addingTimeInterval(Double(i)/20))
    }
    let waves = h.ripples(.maximum)
    #expect(waves.count == 16)
    #expect(waves.first?.age == 0)
    #expect(waves.last!.age < 0.4)
}
