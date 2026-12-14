import GardenCore
import Testing
import Foundation

private let wifi = Reading(signal: -64, noise: -94, channel: "5 GHz", band: .five)!

@Test func routerOnlyKeepsJustTheLivePair() {
    let pair = Connections(reading: wifi, cache: .example, expanded: false)
    #expect(pair.points.map(\.id) == [.mac, .router(.five)])
    #expect(pair.points.first?.position != pair.points.last?.position)
    #expect(Connections(reading: nil, cache: .example, expanded: true).points.isEmpty)
}

@Test func expandedUsesOnlyAvailableSources() {
    var cache = BandCache()
    for band in [RadioBand.low, .low, .five] { cache.add(band: band, signal: -40) }
    let branches = Connections(reading: wifi, cache: cache, expanded: true)
    #expect(branches.points.map(\.id) == [.mac, .router(.five), .nearby(0), .nearby(1), .nearby(2)])
    let quiet = Connections(reading: wifi, cache: nil, expanded: true)
    #expect(quiet.points.map(\.id) == [.mac, .router(.five)])
    #expect(branches.points[1].brightness == BandField(wifi).vector.y)
}

@Test func unknownBandDoesNotImplyAnyParticularFrequency() {
    let reading = Reading(signal: -71, noise: -96, channel: "ch 1")!
    var cache = BandCache()
    for band in RadioBand.allCases { cache.add(band: band, signal: -65) }
    let points = Connections(reading: reading, cache: cache, expanded: true).points
    #expect(points.map(\.id) == [.mac, .router(nil), .nearby(0), .nearby(1), .nearby(2)])
    #expect(Set(points.map(\.position)).count == points.count)
}

@Test func rotationChangesPositionsButPreservesLightAndSource() {
    let base = Connections(reading: wifi, cache: .example, expanded: true)
    let rotated = Connections(reading: wifi, cache: .example, expanded: true,
                              yaw: 1, pitch: -0.75, compact: true)
    #expect(base.points.map(\.id) == rotated.points.map(\.id))
    #expect(base.points.map(\.brightness) == rotated.points.map(\.brightness))
    #expect(base.points.map(\.position) != rotated.points.map(\.position))
    #expect(rotated.points.allSatisfy { abs($0.position.x) < 1 && abs($0.position.y) < 1 })
}

@Test func volumeRespondsToBytesIndependentlyOfPacketCount() throws {
    func counters(_ rx: UInt64, _ tx: UInt64) -> Counters {
        Counters(rx: rx, tx: tx, packetsIn: 3, packetsOut: 9, errorsIn: 0, errorsOut: 0, drops: 0)
    }
    let start = counters(0,0)
    let small = try #require(counters(10,20).change(since: start, interval: 1))
    let large = try #require(counters(10,500).change(since: start, interval: 1))
    #expect(small.volumeLight < large.volumeLight)
    #expect(small.brightness == large.brightness)
    #expect(start.change(since: start, interval: 1)?.volumeLight == 0)
    #expect(counters(11_000_000,0).change(since: start, interval: 1)?.volumeLight == 1)
}

@Test func cacheOrderDoesNotMoveLightsAndMissingNoiseIsDistinct() {
    var a = BandCache(), b = BandCache()
    for index in 0..<40 {
        a.add(band: .five, signal: -40-index, noise: index == 1 ? -87 : 0)
        b.add(band: .five, signal: -79+index, noise: index == 38 ? -87 : 0)
    }
    #expect(a == b)
    #expect(a.values[.five]?.count == 40)
    #expect(a.lights.count == 24)
    #expect(a.lights.last?.signal == -63)
    let points = Connections(reading: wifi, cache: a, expanded: true).points
    #expect(points[2].vector.z < 0)
    #expect(points[3].noise == -87)
    #expect(points[3].vector.z > 0)
    #expect(Set(points.map(\.position)).count == points.count)
}

@Test func onlyMeasuredNoiseChangesLaunchLocalPulses() {
    var history = History(cadence: .live)
    let date = Date()
    func append(_ signal: Int, _ noise: Int) {
        let now = date.addingTimeInterval(Double(history.samples.count) * 0.25)
        history.append(Reading(signal: signal, noise: noise, channel: "5 GHz", band: .five)!, at: now)
    }
    append(-55,-93)
    append(-70,-93)
    #expect(history.ripples(.high, noiseOnly: true).isEmpty)
    #expect(history.ripples(.high).count == 1)
    append(-70,-92)
    #expect(history.ripples(.high, noiseOnly: true).count == 1)
    #expect(history.ripples(.standard, noiseOnly: true).isEmpty)
    append(-70,0)
    append(-70,-86)
    #expect(history.ripples(.high, noiseOnly: true).isEmpty)
    history.interrupt()
    append(-70,-97)
    #expect(history.ripples(.high, noiseOnly: true).isEmpty)
}
