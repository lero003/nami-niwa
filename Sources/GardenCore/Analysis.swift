import Foundation

public struct Link: Equatable, Sendable {
    public let rate: Double?
    public let power: Int?
    public let width: Int?
    public let phy: String?
    public let received: UInt32?
    public let sent: UInt32?

    public init(rate: Double = 0, power: Int = 0, width: Int? = nil, phy: String? = nil,
                received: UInt32? = nil, sent: UInt32? = nil) {
        self.rate = rate.isFinite && rate > 0 ? rate : nil
        self.power = power > 0 ? power : nil
        self.width = width
        self.phy = phy
        self.received = received
        self.sent = sent
    }

    public func bytesPerSecond(since prior: Link, interval: Double) -> Double? {
        // The 32-bit interface counters can wrap or reset. Skip that interval.
        guard interval > 0, interval <= 3,
              let received, let sent, let oldIn = prior.received, let oldOut = prior.sent,
              received >= oldIn, sent >= oldOut else { return nil }
        return (Double(received - oldIn) + Double(sent - oldOut)) / interval
    }
}

public struct SignalStats: Equatable, Sendable {
    public let mean: Double
    public let deviation: Double
    public let range: Int
    public let rate: Double?
    public let traffic: Double?
    public let count: Int

    init?(_ rows: ArraySlice<Sample>) {
        guard let first = rows.first, rows.count >= 2 else { return nil }
        let values = rows.map { $0.reading.signal }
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
    }
}

public struct Variation: Equatable, Sendable {
    public let recent: SignalStats
    public let reference: SignalStats
    public var shift: Double { recent.mean - reference.mean }

    // Display-only normalization. Never interpret this as a detection probability.
    public var glow: Float {
        let excess = max(0, recent.deviation - reference.deviation)
        let drift = max(0, abs(shift) - max(0.5, reference.deviation))
        return Float(1 - exp(-excess - 0.45 * drift))
    }
}

extension History {
    func window(ending end: Date, seconds: Double) -> SignalStats? {
        let start = end.addingTimeInterval(-seconds)
        guard let last = samples.lastIndex(where: { $0.date <= end }),
              let first = samples[..<last].lastIndex(where: { $0.date <= start }) else { return nil }
        let slice = samples[(first + 1)...last]
        let tolerance = 2.5 / Double(cadence.rawValue)
        guard end.timeIntervalSince(samples[last].date) <= tolerance,
              slice.count >= Int(seconds * Double(cadence.rawValue) * 0.7) else { return nil }
        var previous = samples[first]
        for row in slice {
            guard row.date.timeIntervalSince(previous.date) <= tolerance else { return nil }
            previous = row
        }
        return SignalStats(slice)
    }

    public var variation: Variation? {
        guard let end = samples.last?.date,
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
