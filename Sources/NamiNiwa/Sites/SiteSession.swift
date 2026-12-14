import Foundation
import GardenCore
import Observation

struct Station {
    let tag: String
    var name: String
    var point: CGPoint
    var trace: SiteTrace?
    var mark = 0
}

@MainActor @Observable
final class SiteSession {
    private static var left: Station { Station(tag: "A", name: "窓辺", point: CGPoint(x: 0.29,y: 0.46)) }
    private static var right: Station { Station(tag: "B", name: "廊下", point: CGPoint(x: 0.71,y: 0.54)) }
    var a = left
    var b = right
    var align = false
    var metric = SiteMetric.signal
    var position = 0.0
    var playing = false
    var problem: String?
    private(set) var pair: SiteComparison?
    private(set) var issue: String?
    private(set) var busy = false
    private(set) var example = false
    private var started = false

    func begin() async {
        if !started {
            started = true
            await showExample()
        }
    }

    func restorePoints() {
        a.point = Self.left.point
        b.point = Self.right.point
    }

    func clear() {
        playing = false
        example = false
        a = Self.left
        b = Self.right
        a.name = "地点 A"
        b.name = "地点 B"
        align = false
        metric = .signal
        recalculate()
    }

    func showExample() async {
        guard !busy else { return }
        busy = true
        playing = false
        defer { busy = false }
        do {
            let traces = try await Task.detached {
                try (SiteTrace(csv: SiteTrace.exampleCSV(second: false)),
                     SiteTrace(csv: SiteTrace.exampleCSV(second: true)))
            }.value
            a = Self.left
            b = Self.right
            a.trace = traces.0
            b.trace = traces.1
            align = true
            metric = .signal
            example = true
            recalculate()
            position = 21
        } catch { problem = error.localizedDescription }
    }

    func load(second: Bool, read: @escaping @Sendable () throws -> SiteTrace) async {
        guard !busy else { return }
        busy = true
        playing = false
        defer { busy = false }
        do {
            let trace = try await Task.detached(operation: read).value
            if example { clear() }
            if second { b.trace = trace; b.mark = 0 }
            else { a.trace = trace; a.mark = 0 }
            align = false
            recalculate()
        } catch { problem = error.localizedDescription }
    }

    nonisolated static func readFile(_ url: URL) throws -> SiteTrace {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw SiteError.format }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: SiteTrace.limit + 1) ?? Data()
        guard data.count <= SiteTrace.limit else { throw SiteError.tooLarge }
        guard let csv = String(data: data, encoding: .utf8) else { throw SiteError.format }
        return try SiteTrace(csv: csv)
    }

    func recalculate() {
        playing = false
        position = 0
        pair = nil
        issue = nil
        guard let first = a.trace, let second = b.trace else { return }
        do {
            pair = try SiteComparison(first,second,metric: metric,align: align,markA: a.mark,markB: b.mark)
        } catch { issue = error.localizedDescription }
    }
}
