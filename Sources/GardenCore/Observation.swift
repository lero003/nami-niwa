import Foundation

public struct Reading: Equatable, Sendable {
    public let signal: Int
    public let noise: Int?
    public let channel: String
    public let band: RadioBand?
    public let link: Link

    public init?(signal: Int, noise: Int, channel: String, band: RadioBand? = nil, link: Link = Link()) {
        guard (-127 ... -1).contains(signal) else { return nil }
        self.signal = signal
        self.noise = (-127 ... -1).contains(noise) ? noise : nil
        self.channel = channel
        self.band = band
        self.link = link
    }

    public var noiseWeight: Float? { noise.map { min(1, max(0, Float($0 + 100) / 30)) } }

    public var snr: Int? { noise.map { signal - $0 } }

    public static func demo(_ second: Int) -> Self {
        let t = Double(second)
        let pulse = pow(max(0, cos(t * 0.23)), 8)
        let swell = sin(t * 0.55) * 2 + cos(t * 0.17) * 2
        let signal = -52 + swell - pulse * 8 + sin(t * 1.97)
        let noise = -94 + sin(t * 0.9) + pulse * 13 + 2 * cos(t * 0.37)
        let index = UInt64(max(second, 0))
        let counters = Counters(rx: index * 50000, tx: index * 9000, packetsIn: index * 40,
                                packetsOut: index * 12, errorsIn: index / 9, errorsOut: 0, drops: 0)
        return Reading(signal: Int(signal.rounded()), noise: Int(noise.rounded()), channel: "2.4 GHz  ·  ch 6", band: .low,
                       link: Link(rate: pulse > 0.5 ? 72 : 144, width: 20, phy: "802.11n", counters: counters))!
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

    public let cadence: History.Cadence
    public let interval: Double?
    public let flow: Flow?
    public let followsGap: Bool
    public fileprivate(set) var markedAt: Date?
    public var marked: Bool { markedAt != nil }
}

public struct SampleDensity: Equatable, Sendable {
    public let count: Int
    let seconds: Int
    let targetHz: Int
    public var actualHz: Double { Double(count) / Double(seconds) }
    public var coverage: Double { min(1, actualHz / Double(targetHz)) }
    public var isSparse: Bool { coverage < 0.7 }
}

public struct History: Sendable {
    public static let span = 120.0
    public private(set) var samples: [Sample] = []
    private var sequence = 0
    public private(set) var interrupted = false
    public private(set) var timeline = Timeline()

    public mutating func interrupt() { interrupted = true }

    public mutating func setCadence(_ newValue: Cadence) {
        guard newValue != cadence else { return }
        cadence = newValue
        interrupted = true
    }

    public enum Cadence: Int, CaseIterable, Sendable {
        case slow = 1, live = 4, fast = 10, rapid = 20
        public static let demo = Self.slow
        public var gapThreshold: Double { 2.5 * seconds }
        public var seconds: Double { 1 / Double(rawValue) }
    }

    public private(set) var cadence: Cadence

    public init(cadence: Cadence = .demo) { self.cadence = cadence }

    public mutating func append(_ reading: Reading, at date: Date) {
        if let previous = samples.last, previous.reading.channel != reading.channel || date <= previous.date {
            samples.removeAll()
            timeline = Timeline()
            interrupted = false
        }
        let delta = samples.last.map { date.timeIntervalSince($0.date) } ?? 0
        let interval = !interrupted && delta > 0 ? delta : nil
        let gap = interrupted || delta > cadence.gapThreshold
        interrupted = false
        if let first = samples.first, date.timeIntervalSince(first.date) > Self.span {
            samples.removeFirst(samples.prefix { date.timeIntervalSince($0.date) > Self.span }.count)
        }
        var flow: Flow?
        var signalStep: Int?
        var noiseStep: Int?
        var peak = 0.0
        var change = 0.0
        if let last = samples.last, !gap {
            flow = reading.link.flow(since: last.reading.link, interval: delta)
            signalStep = abs(last.reading.signal - reading.signal)
            noiseStep = last.reading.noise.flatMap { n in reading.noise.map { abs(n - $0) } }
            let step = Double(max(signalStep ?? 0, noiseStep ?? 0))
            peak = max(step, last.peak * exp(-delta / 0.65))
            let strength = Sensitivity.standard.amplitude(for: step)
            change = min(1, max(strength, last.change * exp(-delta / 2.8)))
        }
        sequence += 1
        let sample = Sample(id: sequence, date: date, reading: reading, change: change,
                              signalStep: signalStep, noiseStep: noiseStep, peak: peak,
                              cadence: cadence, interval: interval, flow: flow, followsGap: gap)
        samples.append(sample)
        timeline.record(sample)
    }

    public func nearest(to date: Date) -> Sample? {
        let nearest = samples.min {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        }
        guard let nearest, abs(nearest.date.timeIntervalSince(date)) <= 1.5 * nearest.cadence.seconds else { return nil }
        return nearest
    }

    /// A cursor inside a break stays empty even close to the edge of the break.
    public func selected(at cursor: Date?) -> Sample? {
        guard let cursor else { return samples.last }
        guard let first = samples.first, first.date <= cursor,
              let next = samples.first(where: { $0.date >= cursor }),
              !next.followsGap || next.date == cursor else { return nil }
        return nearest(to: cursor)
    }

    public mutating func mark(at date: Date? = nil) {
        guard !interrupted, let current = samples.last, !current.marked else { return }
        samples[samples.count - 1].markedAt = date ?? current.date
        timeline.mark(current.date)
    }

    // Evaluate only complete, contiguous windows. The marked sample belongs to neither side.
    public func comparison(at mark: Sample) -> Comparison? {
        guard mark.marked, let first = samples.first, let last = samples.last,
              mark.date.timeIntervalSince(first.date) >= 10, last.date.timeIntervalSince(mark.date) >= 10,
              let i = samples.firstIndex(where: { $0.id == mark.id && $0.date == mark.date }) else { return nil }
        let lower = samples[..<i].lastIndex { mark.date.timeIntervalSince($0.date) > 10 }.map { $0 + 1 } ?? 0
        guard let upper = samples[(i+1)...].lastIndex(where: { $0.date.timeIntervalSince(mark.date) <= 10 }),
              lower < i, !samples[(lower+1)...upper].contains(where: \.followsGap),
              mark.date.timeIntervalSince(samples[lower].date) >= 10 - 1.5 * mark.cadence.seconds,
              samples[upper].date.timeIntervalSince(mark.date) >= 10 - 1.5 * mark.cadence.seconds else { return nil }
        let before = samples[lower..<i]
        let after = samples[(i+1)...upper]
        func difference(_ key: (Reading) -> Int?) -> Double? {
            let a = before.compactMap { key($0.reading) }
            let b = after.compactMap { key($0.reading) }
            guard a.count == before.count, b.count == after.count else { return nil }
            return Double(b.reduce(0, +)) / Double(b.count) - Double(a.reduce(0, +)) / Double(a.count)
        }
        return Comparison(signal: difference { $0.signal }, noise: difference { $0.noise }, snr: difference { $0.snr },
                          before: SampleDensity(count: before.count, seconds: 10, targetHz: mark.cadence.rawValue),
                          after: SampleDensity(count: after.count, seconds: 10, targetHz: mark.cadence.rawValue))
    }

    public struct Comparison: Equatable, Sendable {
        public let signal: Double?
        public let noise: Double?
        public let snr: Double?
        public let before, after: SampleDensity
        public var isSparse: Bool { before.isSparse || after.isSparse }
    }

    public static func demo(until end: Date, length: Int = 120) -> Self {
        var history = Self()
        for i in 0...length {
            history.append(.demo(i), at: end.addingTimeInterval(Double(i - length)))
        }
        return history
    }

    public func csv(isDemo: Bool) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines = ["source,time_utc,channel,rssi_dBm,noise_dBm,snr_dB,mark,tx_rate_Mbps,tx_power_mW,width_MHz,phy,wifi_bytes_per_s,interval_s,gap,rx_Bps,tx_Bps,rx_pps,tx_pps,rx_errors,tx_errors,input_drops,target_Hz,mark_event_utc"]
        for sample in samples {
            let r = sample.reading
            let flow = sample.flow
            let traffic = flow.map { $0.rx + $0.tx }
            var row = [isDemo ? "demo" : "live", iso.string(from: sample.date), r.channel,
                       String(r.signal), r.noise.map(String.init) ?? "", r.snr.map(String.init) ?? "",
                       sample.marked ? "1" : "0"]
            row.append(r.link.rate.map { String($0) } ?? "")
            row.append(r.link.power.map(String.init) ?? "")
            row.append(r.link.width.map(String.init) ?? "")
            row.append(r.link.phy ?? "")
            row.append(traffic.map { String($0.rounded()) } ?? "")
            row.append(sample.interval.map { String($0) } ?? "")
            row.append(sample.followsGap ? "1" : "0")
            for number in [flow?.rx, flow?.tx, flow?.packetsIn, flow?.packetsOut] {
                row.append(number.map { String($0) } ?? "")
            }
            for number in [flow?.errorsIn, flow?.errorsOut, flow?.drops] {
                row.append(number.map(String.init) ?? "")
            }
            row.append(String(sample.cadence.rawValue))
            row.append(sample.markedAt.map { iso.string(from: $0) } ?? "")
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
    public var strengthNow: Float { amplitude * exp(-age / 0.65) }
}

extension History {
    public func noiseResponse(_ sensitivity: Sensitivity) -> Float {
        ripples(sensitivity, noiseOnly: true).map(\.strengthNow).max() ?? 0
    }

    public func ripples(_ sensitivity: Sensitivity, noiseOnly: Bool = false) -> [Ripple] {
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
            if !noiseOnly { launch(sample.reading.signal - previous.reading.signal, at: -0.39) }
            if noiseOnly && sample.reading.noise == nil { break }
            if let noise = sample.reading.noise, let oldNoise = previous.reading.noise {
                launch(noise - oldNoise, at: 0.39)
            }
            if waves.count >= 16 { break }
        }
        return Array(waves.prefix(16))
    }
}
