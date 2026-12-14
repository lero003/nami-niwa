import Foundation

/// Core WLAN's channel band, independent of the channel number and UI language.
public enum RadioBand: Int, CaseIterable, Sendable {
    case low = 1, five, six

    public var label: String {
        switch self {
        case .low: "2.4 GHz"
        case .five: "5 GHz"
        case .six: "6 GHz"
        }
    }
}

/// Reduce the OS cache immediately. The results can include the current network.
/// These are counts of cached records, never device counts or channel occupancy.
public struct BandCache: Equatable, Sendable {
    public struct Stats: Equatable, Sendable {
        public fileprivate(set) var count: Int
        public fileprivate(set) var strongest: Int
    }

    public struct Light: Equatable, Sendable {
        public let signal: Int
        public let noise: Int?
    }

    // Only one snapshot of signal/noise pairs, no identifiers or history.
    public static let limit = 24
    public private(set) var lights: [Light] = []
    public private(set) var values: [RadioBand: Stats] = [:]
    public init() {}

    public mutating func add(band: RadioBand?, signal: Int, noise: Int = 0) {
        guard let band, (-127 ... -1).contains(signal) else { return }
        let light = Light(signal: signal, noise: (-127 ... -1).contains(noise) ? noise : nil)
        let index = lights.firstIndex {
            $0.signal < signal || ($0.signal == signal && ($0.noise ?? -128) < (light.noise ?? -128))
        } ?? lights.count
        if index < Self.limit {
            lights.insert(light, at: index)
            if lights.count > Self.limit { lights.removeLast() }
        }
        let old = values[band]
        values[band] = Stats(count: (old?.count ?? 0) + 1, strongest: max(old?.strongest ?? signal, signal))
    }

    public static var example: Self {
        var cache = Self()
        for i in 0..<10 {
            cache.add(band: i < 6 ? .five : .low, signal: -46 - i*4, noise: i%3 == 0 ? -85-i : 0)
        }
        return cache
    }
}

/// Only the connected layer drives waves. Cache aggregates never enter History or trials.
public struct BandField: Sendable {
    public enum Source: String, Sendable {
        case current = "接続中"
        case cached = "周辺記録"
        case demo = "合成"
    }

    public struct Layer: Equatable, Sendable, Identifiable {
        public let band: RadioBand
        public let source: Source
        public let intensity: Float
        public var id: RadioBand { band }
    }

    public private(set) var layers: [Layer] = []
    public private(set) var primary: RadioBand?

    public init(_ reading: Reading? = nil, cache: BandCache? = nil) {
        guard let reading else { return }
        primary = reading.band
        layers = RadioBand.allCases.compactMap { band in
            if band == reading.band {
                return Layer(band: band, source: .current, intensity: Self.light(reading.signal))
            }
            guard let stats = cache?.values[band] else { return nil }
            return Layer(band: band, source: .cached, intensity: Self.light(stats.strongest) * 0.78)
        }
    }

    static func light(_ signal: Int) -> Float {
        0.56 + 0.74 * min(1, max(0, Float(signal + 95) / 60))
    }

    public static func demo(_ reading: Reading, second: Int) -> Self {
        var field = Self()
        field.primary = reading.band
        field.layers = RadioBand.allCases.map { band in
            let t = Double(second + 9 * band.rawValue)
            let signal = band == reading.band ? reading.signal : -70 + Int(10*sin(t * 0.27))
            return Layer(band: band, source: .demo, intensity: light(signal))
        }
        return field
    }

    /// RGB slots carry band weights. W selects the only layer driven by live deltas.
    public var vector: SIMD4<Float> {
        var result = SIMD4<Float>(0, 0, 0, Float(primary?.rawValue ?? 0))
        for layer in layers { result[layer.band.rawValue-1] = layer.intensity }
        return result
    }
}
