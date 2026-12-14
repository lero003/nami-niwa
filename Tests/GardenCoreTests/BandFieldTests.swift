import Testing
import GardenCore

private let connected = Reading(signal: -72, noise: -95, channel: "5 GHz", band: .five)!

@Test func cacheAggregatesOnlyValidMeasurements() {
    var cache = BandCache()
    cache.add(band: .low, signal: -88)
    cache.add(band: .low, signal: -59)
    cache.add(band: .low, signal: -80)
    cache.add(band: .five, signal: 0)
    cache.add(band: .six, signal: -128)
    cache.add(band: nil, signal: -55)
    #expect(cache.values.count == 1)
    #expect(cache.values[.low]?.count == 3)
    #expect(cache.values[.low]?.strongest == -59)
}

@Test func currentBandWinsAndUnseenBandsStayDark() {
    var cache = BandCache()
    cache.add(band: .low, signal: -74)
    cache.add(band: .five, signal: -30)
    let field = BandField(connected, cache: cache)
    #expect(field.layers.map(\.source) == [.cached, .current])
    #expect(field.vector.x > 0 && field.vector.z == 0 && field.vector.w == 2)
    #expect(field.vector.y == BandField(connected).vector.y)
    cache.add(band: .low, signal: -48)
    #expect(BandField(connected, cache: cache).vector.x > field.vector.x)
    #expect(BandField(nil, cache: cache).layers.isEmpty)
    #expect(BandField(connected).layers.map(\.band) == [.five])
}

@Test func demoAndUnknownChannelsCannotIntroducePhantomLiveLayers() {
    let demo = BandField.demo(.demo(42), second: 42)
    #expect(demo.layers.map(\.band) == [.low, .five, .six])
    #expect(demo.layers.allSatisfy { $0.source == .demo })
    #expect(BandField(Reading(signal: -50, noise: -94, channel: "ch 1")).vector == .zero)
    #expect(RadioBand(rawValue: 0) == nil)
}

@Test(arguments: RadioBand.allCases)
func bandWeightsMatchShaderSlots(_ band: RadioBand) {
    var cache = BandCache()
    cache.add(band: band, signal: -60)
    let r = Reading(signal: -67, noise: -94, channel: band.label, band: band)!
    let weights = BandField(r, cache: cache).vector
    #expect(weights.w == Float(band.rawValue))
    for other in RadioBand.allCases {
        #expect((weights[other.rawValue-1] > 0) == (other == band))
    }
}
