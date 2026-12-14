import Foundation

public struct SiteComparison: Sendable {
    public struct Track: Sendable {
        public let values: [Double?]
        public let density: [SampleDensity?]
        public let baseline: Double
        public var missing: Int { values.filter { $0 == nil }.count }
        public func shift(at index: Int) -> Double? { values[index].map { $0 - baseline } }
    }

    public let a, b: Track
    public let start: Date
    public let reference: Range<Int>
    public let offsetMS: Int
    public let marksA, marksB: [Double]
    public let commonCount: Int
    public let metric: SiteMetric
    public let isDemo: Bool
    public let aligned: Bool
    public var count: Int { a.values.count }

    /// Positive offset moves B later. No correction is inferred from the radio measurements.
    public init(_ left: SiteTrace, _ right: SiteTrace, metric: SiteMetric = .signal,
                align: Bool = false, markA: Int = 0, markB: Int = 0) throws {
        guard left.isDemo == right.isDemo else { throw SiteError.unmatchedSources }
        guard left != right else { throw SiteError.duplicate }
        let shift: Int
        if align {
            guard left.marks.indices.contains(markA), right.marks.indices.contains(markB) else {
                throw SiteError.noMark
            }
            shift = SiteTrace.ms(left.marks[markA]) - SiteTrace.ms(right.marks[markB])
        } else { shift = 0 }
        let origin = max(left.rows[0].ms, right.rows[0].ms + shift)
        let end = min(left.rows.last!.ms, right.rows.last!.ms + shift)
        let length = (end - origin) / 1000
        guard length >= 10 else { throw SiteError.noOverlap }

        func bins(_ trace: SiteTrace, start: Int) -> (values: [Double?], density: [SampleDensity?]) {
            var sum = [Int](repeating: 0, count: length)
            var counts = sum, rates = sum
            var invalid = [Bool](repeating: false, count: length)
            var prior: SiteTrace.Row?
            for row in trace.rows {
                let t = row.ms - start
                if row.gap, let prior {
                    // Mask all bins intersecting the interruption, including partial seconds.
                    let lower = max(0, min(t, prior.ms + 1000/prior.hz - start)) / 1000
                    let upper = min(length, max(0,t + 999) / 1000)
                    if lower < upper { for i in lower..<upper { invalid[i] = true } }
                    else if (0..<length*1000).contains(t) { invalid[t/1000] = true }
                }
                prior = row
                guard t >= 0, t < length*1000 else { continue }
                let i = t/1000
                rates[i] = row.hz
                if let value = row.value(metric) {
                    sum[i] += value
                    counts[i] += 1
                } else { invalid[i] = true }
            }
            let density: [SampleDensity?] = counts.indices.map { i in
                guard !invalid[i], counts[i] > 0 else { return nil }
                return SampleDensity(count: counts[i], seconds: 1, targetHz: rates[i])
            }
            let values = counts.indices.map { i in
                density[i].map { Double(sum[i]) / Double($0.count) }
            }
            return (values, density)
        }

        let first = bins(left, start: origin)
        let second = bins(right, start: origin-shift)
        let valid = first.values.indices.map {
            first.density[$0]?.isSparse == false && second.density[$0]?.isSparse == false
        }
        var run = 0
        var range: Range<Int>?
        for i in valid.indices {
            run = valid[i] ? run + 1 : 0
            if run == 10 { range = (i-9)..<(i+1); break }
        }
        guard let range else { throw SiteError.noReference }
        func track(_ bins: (values: [Double?], density: [SampleDensity?])) -> Track {
            let base = bins.values[range].compactMap { $0 }.sorted()
            return Track(values: bins.values, density: bins.density, baseline: (base[4]+base[5])/2)
        }
        a = track(first)
        b = track(second)
        self.metric = metric
        isDemo = left.isDemo
        aligned = align
        reference = range
        commonCount = valid.filter { $0 }.count
        offsetMS = shift
        start = SiteTrace.date(origin)
        marksA = left.marks.map { Double(SiteTrace.ms($0)-origin)/1000 }
        marksB = right.marks.map { Double(SiteTrace.ms($0)+shift-origin)/1000 }
    }

    /// One row per shared second, with both clocks. Never fill an absent value with zero.
    public func csv() -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let key: String
        switch metric {
        case .signal: key = "rssi_dBm"
        case .noise: key = "noise_dBm"
        case .snr: key = "snr_dB"
        }
        var rows = ["source,a_utc,b_original_utc,alignment,b_offset_ms,reference,a_\(key),b_\(key),a_baseline,b_baseline,a_shift_dB,b_shift_dB"]
        for i in a.values.indices {
            let t = start.addingTimeInterval(Double(i))
            var row = [isDemo ? "demo" : "live", iso.string(from: t),
                       iso.string(from: t.addingTimeInterval(-Double(offsetMS)/1000)),
                       aligned ? "mark" : "utc", String(offsetMS), reference.contains(i) ? "1" : "0"]
            // Keep the existing CSV schema. Reference-only seconds are shown in the UI.
            let useA = a.density[i]?.isSparse == false
            let useB = b.density[i]?.isSparse == false
            for value in [useA ? a.values[i] : nil, useB ? b.values[i] : nil, a.baseline, b.baseline,
                          useA ? a.shift(at: i) : nil, useB ? b.shift(at: i) : nil] {
                row.append(value.map { String($0) } ?? "")
            }
            rows.append(row.joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }
}
