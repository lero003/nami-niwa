import Foundation

public struct Summary: Equatable, Sendable {
    public private(set) var count = 0
    public private(set) var minimum: Int?
    public private(set) var maximum: Int?
    private var sum = 0
    public var mean: Double? { count == 0 ? nil : Double(sum)/Double(count) }

    mutating func record(_ value: Int?) {
        guard let value else { return }
        count += 1
        sum += value
        minimum = min(minimum ?? value, value)
        maximum = max(maximum ?? value, value)
    }
}

public struct Second: Identifiable, Sendable {
    public let id: Int
    public var date: Date { Date(timeIntervalSince1970: Double(id)) }
    public private(set) var signal = Summary()
    public private(set) var noise = Summary()
    public private(set) var snr = Summary()
    public private(set) var marks: [Date] = []
    public private(set) var followsGap = false

    mutating func record(_ sample: Sample) {
        // Never average measurements across a break within one second. Keep timed marks.
        if sample.followsGap {
            signal = Summary()
            noise = Summary()
            snr = Summary()
        }
        signal.record(sample.reading.signal)
        noise.record(sample.reading.noise)
        snr.record(sample.reading.snr)
        followsGap = followsGap || sample.followsGap
    }

    mutating func mark(_ date: Date) { marks.append(date) }
}

public struct Timeline: Sendable {
    public static let span = 1800
    public private(set) var seconds: [Second] = []
    public var marks: [Date] { seconds.flatMap(\.marks) }

    public var fiveMinutesAgo: Int? {
        guard let start = seconds.first?.id, let end = seconds.last?.id, end - start >= 300 else { return nil }
        return end - 300
    }

    mutating func record(_ sample: Sample) {
        let id = Int(floor(sample.date.timeIntervalSince1970))
        if seconds.last?.id != id {
            if let first = seconds.first, first.id <= id - Self.span {
                seconds.removeAll { $0.id <= id - Self.span }
            }
            seconds.append(Second(id: id))
        }
        seconds[seconds.count-1].record(sample)
    }

    mutating func mark(_ date: Date) {
        guard !seconds.isEmpty else { return }
        seconds[seconds.count-1].mark(date)
    }

    public func csv(isDemo: Bool) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines = ["source,second_utc,rssi_count,rssi_mean,rssi_min,rssi_max,noise_count,noise_mean,noise_min,noise_max,snr_count,snr_mean,snr_min,snr_max,marks_utc,gap"]
        for second in seconds {
            var fields = [isDemo ? "demo" : "live", iso.string(from: second.date)]
            for metric in [second.signal, second.noise, second.snr] {
                fields.append(String(metric.count))
                fields.append(metric.mean.map { String($0) } ?? "")
                fields.append(metric.minimum.map(String.init) ?? "")
                fields.append(metric.maximum.map(String.init) ?? "")
            }
            fields.append(second.marks.map { iso.string(from: $0) }.joined(separator: "|"))
            fields.append(second.followsGap ? "1" : "0")
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
