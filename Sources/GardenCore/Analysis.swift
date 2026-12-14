import Foundation

public struct SignalStats: Equatable, Sendable {
    public let median, mad: Double
    public let transitions: Int
    public let mean: Double
    public let deviation: Double
    public let range: Int
    public let rate: Double?
    public let traffic: Double?
    public let trafficCoverage: Double
    public let count: Int

    init?(_ rows: ArraySlice<Sample>) {
        guard let first = rows.first, rows.count >= 2 else { return nil }
        let values = rows.map { $0.reading.signal }
        func middle(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return (sorted[(sorted.count-1)/2] + sorted[sorted.count/2]) / 2
        }
        let mid = middle(values.map(Double.init))
        median = mid
        mad = middle(values.map { abs(Double($0) - mid) })
        transitions = zip(values, values.dropFirst()).filter { $0.0 != $0.1 }.count
        let center = Double(values.reduce(0, +)) / Double(values.count)
        mean = center
        deviation = sqrt(values.reduce(0.0) { sum, x in
            let d = Double(x) - center
            return sum + d * d
        } / Double(values.count))
        range = (values.max() ?? 0) - (values.min() ?? 0)
        count = values.count
        let rates = rows.compactMap { $0.reading.link.rate }
        rate = rates.count == rows.count ? rates.reduce(0, +) / Double(rates.count) : nil
        var bytes = 0.0
        var duration = 0.0
        var previous = first
        for row in rows.dropFirst() {
            let elapsed = row.date.timeIntervalSince(previous.date)
            if let flow = row.reading.link.bytesPerSecond(since: previous.reading.link, interval: elapsed) {
                duration += elapsed
                bytes += flow * elapsed
            }
            previous = row
        }
        traffic = duration > 0 ? bytes / duration : nil
        let span = previous.date.timeIntervalSince(first.date)
        trafficCoverage = span > 0 ? min(1, duration/span) : 0
    }
}

public struct Variation: Equatable, Sendable {
    public let recent: SignalStats
    public let reference: SignalStats
    // Only sustained changes add a halo to the link. One excursion has at most two edges.
    public var linkGlow: Float { recent.transitions >= 3 ? glow : 0 }

    public var shift: Double { recent.mean - reference.mean }

    // Display-only normalization. Never interpret this as a detection probability.
    public var glow: Float {
        let excess = max(0, recent.deviation - reference.deviation)
        let drift = max(0, abs(shift) - max(0.5, reference.deviation))
        // A single one-bin excursion should not light up the whole field.
        // Keep the instantaneous ripple independent of this slow response.
        let sustained = recent.range <= 1 && recent.transitions <= 2 ? 0.25 : 1.0
        return Float(1 - exp(-excess * sustained - 0.45 * drift))
    }
}

extension History {
    /// Neutral at 0.5. Compare only with the preceding three seconds of this segment.
    public func linkWidth(_ sensitivity: Sensitivity) -> Float {
        guard let latest = samples.last, !latest.followsGap else { return 0.5 }
        var total = 0, count = 0
        for row in samples.dropLast().reversed() {
            if latest.date.timeIntervalSince(row.date) > 3 { break }
            total += row.reading.signal
            count += 1
            if row.followsGap { break }
        }
        guard count > 0 else { return 0.5 }
        let delta = Double(latest.reading.signal) - Double(total) / Double(count)
        let gain = Float(sensitivity.amplitude(for: abs(delta)))
        return 0.5 + (delta > 0 ? gain : -gain) * 0.45
    }

    func window(ending end: Date, seconds: Double) -> SignalStats? {
        let start = end.addingTimeInterval(-seconds)
        guard let last = samples.lastIndex(where: { $0.date <= end }),
              let first = samples[..<last].lastIndex(where: { $0.date <= start }) else { return nil }
        let slice = samples[(first + 1)...last]
        let tolerance = cadence.gapThreshold
        guard end.timeIntervalSince(samples[last].date) <= tolerance,
              slice.count >= Int(seconds * Double(cadence.rawValue) * 0.7) else { return nil }
        var previous = samples[first]
        for row in slice {
            guard !row.followsGap, row.date.timeIntervalSince(previous.date) <= tolerance else { return nil }
            previous = row
        }
        return SignalStats(slice)
    }

    public var variation: Variation? {
        guard !interrupted, let end = samples.last?.date,
              let recent = window(ending: end, seconds: 2),
              let reference = window(ending: end.addingTimeInterval(-2), seconds: 20) else { return nil }
        return Variation(recent: recent, reference: reference)
    }
}

/// Timed instructions for a voluntary experiment. No labels are inferred from RSSI.
public enum Trial: Equatable, Sendable {
    case ready
    case running(start: Date, elapsed: Int)
    case finished(first: SignalStats, second: SignalStats)
    case interrupted

    public var active: Bool {
        if case .running = self { return true }
        return false
    }

    public mutating func advance(in history: History) {
        guard case let .running(start, _) = self else { return }
        guard let sample = history.samples.last, sample.date >= start,
              history.samples.first?.date ?? .distantFuture <= start,
              !sample.followsGap else { self = .interrupted; return }
        let elapsed = sample.date.timeIntervalSince(start)
        if elapsed < 24 {
            self = .running(start: start, elapsed: Int(elapsed))
            return
        }
        guard let first = history.window(ending: start.addingTimeInterval(10), seconds: 10),
              let second = history.window(ending: start.addingTimeInterval(24), seconds: 10) else {
            self = .interrupted
            return
        }
        self = .finished(first: first, second: second)
    }
}
