import Foundation

public struct Reading: Equatable, Sendable {
    public let signal: Int
    public let noise: Int?
    public let channel: String
    public let link: Link

    public init?(signal: Int, noise: Int, channel: String, link: Link = Link()) {
        guard (-127 ... -1).contains(signal) else { return nil }
        self.signal = signal
        self.noise = (-127 ... -1).contains(noise) ? noise : nil
        self.channel = channel
        self.link = link
    }

    public var snr: Int? { noise.map { signal - $0 } }

    public static func demo(_ second: Int) -> Self {
        let t = Double(second)
        let pulse = pow(max(0, cos(t * 0.23)), 8)
        let swell = sin(t * 0.55) * 2 + cos(t * 0.17) * 2
        let signal = -52 + swell - pulse * 8 + sin(t * 1.97)
        let noise = -94 + sin(t * 0.9) + pulse * 13 + 2 * cos(t * 0.37)
        return Reading(signal: Int(signal.rounded()), noise: Int(noise.rounded()), channel: "2.4 GHz  ·  ch 6",
                       link: Link(rate: pulse > 0.5 ? 72 : 144, width: 20, phy: "802.11n"))!
    }
}

public enum Sensitivity: String, CaseIterable, Sendable {
    case standard, high, maximum

    func amplitude(for step: Double) -> Double {
        switch self {
        case .standard: min(1, max(0, (step - 1) / 8))
        case .high: 1 - exp(-0.58 * step)
        case .maximum: 1 - exp(-1.3 * step)
        }
    }
}

public struct Sample: Sendable, Identifiable {
    public let id: Int
    public let date: Date
    public let reading: Reading
    public let change: Double
    // Unscaled differences in dB. The short envelope lets adjacent 1 dB steps
    // produce separate pulses, independently of the original, slower response.
    public let signalStep: Int?
    public let noiseStep: Int?
    fileprivate let peak: Double

    public func response(_ sensitivity: Sensitivity) -> Double {
        sensitivity == .standard ? change : sensitivity.amplitude(for: peak)
    }

    public let followsGap: Bool
    public var marked = false
}

public struct History: Sendable {
    public static let span = 120.0
    public private(set) var samples: [Sample] = []
    private var sequence = 0

    public enum Cadence: Int, Sendable {
        case demo = 1
        case live = 4
    }

    public let cadence: Cadence
    public var comparisonCount: Int { 10 * cadence.rawValue }

    public init(cadence: Cadence = .demo) { self.cadence = cadence }

    public mutating func append(_ reading: Reading, at date: Date) {
        let delta = samples.last.map { date.timeIntervalSince($0.date) } ?? 0
        if let previous = samples.last, previous.reading.channel != reading.channel || delta <= 0 {
            samples.removeAll()
        }
        samples.removeAll { date.timeIntervalSince($0.date) > Self.span }
        var signalStep: Int?
        var noiseStep: Int?
        var peak = 0.0
        var change = 0.0
        if let last = samples.last, delta <= 3 {
            signalStep = abs(last.reading.signal - reading.signal)
            noiseStep = last.reading.noise.flatMap { n in reading.noise.map { abs(n - $0) } }
            let step = Double(max(signalStep ?? 0, noiseStep ?? 0))
            peak = max(step, last.peak * exp(-delta / 0.65))
            let strength = Sensitivity.standard.amplitude(for: step)
            change = min(1, max(strength, last.change * exp(-delta / 2.8)))
        }
        sequence += 1
        samples.append(Sample(id: sequence, date: date, reading: reading, change: change,
                              signalStep: signalStep, noiseStep: noiseStep, peak: peak, followsGap: delta > 3))
    }

    public func nearest(to date: Date) -> Sample? {
        let nearest = samples.min {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        }
        guard let nearest, abs(nearest.date.timeIntervalSince(date)) <= 1.5 else { return nil }
        return nearest
    }

    public mutating func mark() {
        guard !samples.isEmpty else { return }
        samples[samples.count - 1].marked = true
    }

    // Evaluate only complete, contiguous windows. The marked sample belongs to neither side.
    public func comparison(at mark: Sample) -> Comparison? {
        let count = comparisonCount
        guard mark.marked, let index = samples.firstIndex(where: { $0.id == mark.id && $0.date == mark.date }),
              index >= count, index + count < samples.count else { return nil }
        guard !samples[(index - count + 1)...(index + count)].contains(where: \.followsGap) else { return nil }
        let before = samples[(index - count)..<index]
        let after = samples[(index + 1)...(index + count)]
        func difference(_ key: (Reading) -> Int?) -> Double? {
            let a = before.compactMap { key($0.reading) }
            let b = after.compactMap { key($0.reading) }
            guard a.count == count, b.count == count else { return nil }
            return Double(b.reduce(0, +) - a.reduce(0, +)) / Double(count)
        }
        return Comparison(signal: difference { $0.signal }, noise: difference { $0.noise }, snr: difference { $0.snr })
    }

    public struct Comparison: Equatable, Sendable {
        public let signal: Double?
        public let noise: Double?
        public let snr: Double?
    }

    public static func demo(until end: Date) -> Self {
        var history = Self()
        for i in 0...120 {
            history.append(.demo(i), at: end.addingTimeInterval(Double(i - 120)))
        }
        return history
    }

    public func csv(isDemo: Bool) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines = ["source,time_utc,channel,rssi_dBm,noise_dBm,snr_dB,mark,tx_rate_Mbps,tx_power_mW,width_MHz,phy,wifi_bytes_per_s"]
        var previous: Sample?
        for sample in samples {
            let r = sample.reading
            let traffic = previous.flatMap { old in
                r.link.bytesPerSecond(since: old.reading.link, interval: sample.date.timeIntervalSince(old.date))
            }
            previous = sample
            var row = [isDemo ? "demo" : "live", iso.string(from: sample.date), r.channel,
                       String(r.signal), r.noise.map(String.init) ?? "", r.snr.map(String.init) ?? "",
                       sample.marked ? "1" : "0"]
            row.append(r.link.rate.map { String($0) } ?? "")
            row.append(r.link.power.map(String.init) ?? "")
            row.append(r.link.width.map(String.init) ?? "")
            row.append(r.link.phy ?? "")
            row.append(traffic.map { String($0.rounded()) } ?? "")
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// A visual key, never a position estimate. Only new measurement steps launch
/// waves. Reusing the decaying response would invent waves on unchanged samples.
public struct Ripple: Equatable, Sendable {
    public let x: Float
    public let depth: Float
    public let amplitude: Float
    public let age: Float

    public var vector: SIMD4<Float> { SIMD4(x, depth, amplitude, age) }
}

extension History {
    public func ripples(_ sensitivity: Sensitivity) -> [Ripple] {
        guard let end = samples.last?.date else { return [] }
        var waves: [Ripple] = []
        for (sample, previous) in zip(samples.reversed(), samples.reversed().dropFirst()) {
            let age = end.timeIntervalSince(sample.date)
            if age >= 2 || sample.followsGap { break }
            func launch(_ difference: Int, at x: Float) {
                let amplitude = Float(sensitivity.amplitude(for: Double(abs(difference))))
                guard amplitude > 0 else { return }
                let depth: Float = (difference > 0 ? 1 : -1) * (0.14 + 0.16 * amplitude)
                waves.append(Ripple(x: x, depth: depth, amplitude: amplitude, age: Float(age)))
            }
            launch(sample.reading.signal - previous.reading.signal, at: -0.39)
            if let noise = sample.reading.noise, let oldNoise = previous.reading.noise {
                launch(noise - oldNoise, at: 0.39)
            }
            if waves.count >= 16 { break }
        }
        return Array(waves.prefix(16))
    }
}
