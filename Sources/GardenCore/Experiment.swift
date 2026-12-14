import Foundation

public enum TrialOrder: String, CaseIterable, Sendable {
    case stillWalk = "静止 → 歩行"
    case stillStill = "静止 → 静止"
    case walkStill = "歩行 → 静止"

    public var first: String { self == .walkStill ? "歩行" : "静止" }
    public var second: String { self == .stillWalk ? "歩行" : "静止" }

    public func prompt(at elapsed: Int) -> (action: String, remaining: Int) {
        if elapsed < 10 { return (first, 10-elapsed) }
        if elapsed < 14 { return ("次は" + second, 14-elapsed) }
        return (second, max(0,24-elapsed))
    }
}

public struct TrialRecord: Identifiable, Sendable {
    public let id: Date
    public let order: TrialOrder
    public let cadence: History.Cadence
    public let channel: String
    public let first, second: SignalStats

    public init(at date: Date, order: TrialOrder, cadence: History.Cadence, channel: String,
                first: SignalStats, second: SignalStats) {
        id = date
        self.order = order
        self.cadence = cadence
        self.channel = channel
        self.first = first
        self.second = second
    }
}

public struct Timing: Sendable {
    public let meanInterval: Double
    public let missed: Int
    public let transitionsPerSecond: Double
    public let unchanged: Double
}

extension History {
    // Use actual elapsed time, never count repeated integer reports as new changes.
    public var timing: Timing? {
        guard let last = samples.last else { return nil }
        var n = 0, changes = 0
        var duration = 0.0, unchanged = 0.0
        var sameRun = true
        for sample in samples.reversed() {
            guard let dt = sample.interval, sample.cadence == cadence,
                  last.date.timeIntervalSince(sample.date) < 10 else { break }
            let remaining = 10 - last.date.timeIntervalSince(sample.date)
            n += 1
            duration += sample.followsGap ? min(dt, remaining) : dt
            if sample.followsGap { sameRun = false }
            if let step = sample.signalStep, step > 0 {
                changes += 1
                sameRun = false
            }
            if sameRun { unchanged += min(dt, remaining) }
        }
        guard n > 0 else { return nil }
        // Use the whole run: a late read followed by a short interval is not a lost sample.
        let missed = max(0, Int((duration / cadence.seconds).rounded()) - n)
        return Timing(meanInterval: duration/Double(n), missed: missed,
                      transitionsPerSecond: Double(changes)/duration, unchanged: unchanged)
    }

    private var latestFault: Date? {
        guard let end = samples.last?.date else { return nil }
        for sample in samples.reversed() {
            if sample.followsGap || end.timeIntervalSince(sample.date) >= 1 { break }
            if sample.flow?.fault == true { return sample.date }
        }
        return nil
    }
}

public struct NetworkLight: Equatable, Sendable {
    public let packets: Float
    public let faultAge: Float?
}

extension History {
    public func networkLight(packets: Bool, errors: Bool, reduceMotion: Bool) -> NetworkLight {
        guard !reduceMotion, let sample = samples.last else {
            return NetworkLight(packets: 0, faultAge: nil)
        }
        return NetworkLight(packets: packets ? sample.flow?.brightness ?? 0 : 0,
                            faultAge: errors ? latestFault.map { Float(sample.date.timeIntervalSince($0)) } : nil)
    }
}
