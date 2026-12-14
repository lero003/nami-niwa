import Foundation

public enum SiteError: LocalizedError, Equatable {
    case format, aggregated, tooLarge, invalid(Int), mixed, changedChannel, unordered
    case unmatchedSources, duplicate, noOverlap, noReference, noMark

    public var errorDescription: String? {
        switch self {
        case .format: "波庭 v0.5 以降の生データ CSV（⌘S）を選んでください。"
        case .aggregated: "30 分履歴には測定ごとの時刻がありません。メイン画面の ⌘S で保存した CSV を選んでください。"
        case .tooLarge: "1 回の書き出し分（最長 2 分・2 MB 以内）の CSV を選んでください。"
        case .invalid(let line): "CSV の \(line) 行目を読めません。元の CSV を確認してください。"
        case .mixed: "同じファイルに実測とデモが混在しています。"
        case .changedChannel: "チャンネルが変わっています。同じ接続の記録を選んでください。"
        case .unordered: "時刻が重複または逆転しています。元の CSV を確認してください。"
        case .unmatchedSources: "実測と合成は比較できません。もう一方も同じ種類の記録にしてください。"
        case .duplicate: "両地点の記録が同一です。もう一方の Mac の CSV を選んでください。"
        case .noOverlap: "共通の時間が 10 秒未満です。記録の時間帯と印の選択を確認してください。"
        case .noReference: "両地点で毎秒 70% 以上の測定が連続して 10 秒分必要です。指標や測定区間を確認してください。"
        case .noMark: "両地点で同じ合図につけた印を選んでください。"
        }
    }
}

public enum SiteMetric: String, CaseIterable, Sendable {
    case signal = "受信強度", noise = "ノイズ", snr = "SNR"
    public var unit: String { self == .snr ? "dB" : "dBm" }
}

/// The subset of a local raw export needed to compare two stations.
/// No filenames, network identifiers or traffic counters are retained.
public struct SiteTrace: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        let ms, signal: Int
        let noise: Int?
        let hz: Int
        let gap, marked: Bool

        func value(_ metric: SiteMetric) -> Int? {
            switch metric {
            case .signal: signal
            case .noise: noise
            case .snr: noise.map { signal - $0 }
            }
        }
    }

    let rows: [Row]
    public let channel: String
    public let isDemo: Bool
    public var start: Date { Self.date(rows[0].ms) }
    public var end: Date { Self.date(rows[rows.count-1].ms) }
    public let marks: [Date]
    public let medianIntervalMS: Int?
    public let breaks: Int
    public static let limit = 2_000_000

    static func date(_ ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms)/1000) }
    static func ms(_ date: Date) -> Int { Int((date.timeIntervalSince1970*1000).rounded()) }

    public init(csv: String) throws {
        guard csv.utf8.count <= Self.limit else { throw SiteError.tooLarge }
        let lines = csv.drop(while: { $0 == "\u{feff}" }).split(whereSeparator: \.isNewline)
        guard let header = lines.first else { throw SiteError.format }
        let keys = header.split(separator: ",", omittingEmptySubsequences: false)
        if keys.contains("second_utc") { throw SiteError.aggregated }
        guard lines.count > 2, Set(keys).count == keys.count,
              let source = keys.firstIndex(of: "source"), let time = keys.firstIndex(of: "time_utc"),
              let channelIndex = keys.firstIndex(of: "channel"), let rssi = keys.firstIndex(of: "rssi_dBm"),
              let noise = keys.firstIndex(of: "noise_dBm"), let mark = keys.firstIndex(of: "mark"),
              let gap = keys.firstIndex(of: "gap"), let rate = keys.firstIndex(of: "target_Hz") else {
            throw SiteError.format
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var rows: [Row] = []
        var intervals: [Int] = []
        var label: String?
        var demo: Bool?
        for (index, line) in lines.dropFirst().enumerated() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count == keys.count, ["live", "demo"].contains(fields[source]),
                  fields[time].count == 24, let stamp = iso.date(from: String(fields[time])),
                  iso.string(from: stamp) == fields[time],
                  !fields[channelIndex].isEmpty, fields[channelIndex].count <= 40,
                  fields[channelIndex].allSatisfy({ $0.isLetter || $0.isNumber || " .·-".contains($0) }),
                  let signal = Int(fields[rssi]), (-127 ... -1).contains(signal),
                  fields[noise].isEmpty || (-127 ... -1).contains(Int(fields[noise]) ?? 0),
                  ["0","1"].contains(fields[mark]), ["0","1"].contains(fields[gap]),
                  let hz = Int(fields[rate]), let cadence = History.Cadence(rawValue: hz) else {
                throw SiteError.invalid(index + 2)
            }
            let isDemo = fields[source] == "demo"
            if let demo, demo != isDemo { throw SiteError.mixed }
            if let label, label != fields[channelIndex] { throw SiteError.changedChannel }
            demo = isDemo
            label = String(fields[channelIndex])
            let ms = Self.ms(stamp)
            var interrupted = fields[gap] == "1"
            if let previous = rows.last {
                let delta = ms - previous.ms
                guard delta > 0 else { throw SiteError.unordered }
                guard ms - rows[0].ms <= 120_001 else { throw SiteError.tooLarge }
                interrupted = interrupted || previous.hz != hz || Double(delta) / 1000 > cadence.gapThreshold
                if !interrupted { intervals.append(delta) }
            }
            rows.append(Row(ms: ms, signal: signal, noise: Int(fields[noise]), hz: hz,
                            gap: interrupted, marked: fields[mark] == "1"))
        }
        self.rows = rows
        guard let label, let demo else { throw SiteError.format }
        channel = label
        isDemo = demo
        marks = rows.filter(\.marked).map { Self.date($0.ms) }
        breaks = rows.dropFirst().filter(\.gap).count
        intervals.sort()
        let n = intervals.count
        medianIntervalMS = n == 0 ? nil : (intervals[(n-1)/2] + intervals[n/2] + 1) / 2
    }

    /// A shared cue, unlike local fluctuations, can be used to align the clocks.
    public static func exampleCSV(second: Bool) -> String {
        var history = History(cadence: second ? .fast : .live)
        let hz = history.cadence.rawValue
        let origin = Date(timeIntervalSince1970: 1_800_000_000 + (second ? 1.25 : 0))
        for i in 0...60*hz {
            let t = Double(i) / Double(hz)
            if second && (33..<37).contains(t) { continue }
            let local = t - (second ? 41.0 : 21.0)
            let surge = exp(-local*local/13)
            let common = exp(-pow(t-51, 2)/5)
            let sway = sin(t*2.7) * (0.62 + surge*2.5)
            let rssi = (second ? -68.0 : -54.0) + sway - surge*7 + common*4
            let noise = -93 + sin(t*1.5) + 5*surge + 3*common
            let reading = Reading(signal: Int(rssi.rounded()), noise: Int(noise.rounded()),
                                  channel: "5 GHz  ·  ch 36", band: .five)!
            history.append(reading, at: origin.addingTimeInterval(t))
            if i == 12*hz || i == 48*hz { history.mark() }
        }
        return history.csv(isDemo: true)
    }
}
