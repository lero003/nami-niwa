import SwiftUI
import GardenCore
import UniformTypeIdentifiers

struct Dashboard: View {
    let monitor: Monitor
    @State private var error: String?
    @State private var cursor: Date?
    @State private var showTimeline = false
    @State private var showMarks = false

    private var status: String {
        if monitor.paused { return "一時停止中" }
        if monitor.input == .demo { return "デモ再生中" }
        return monitor.current == nil ? "待機中" : "観測中"
    }

    var body: some View {
        let sample = monitor.history.selected(at: cursor)
        VStack(spacing: 15) {
            HStack(spacing: 10) {
                Circle().fill(monitor.paused || monitor.current == nil ? .gray : monitor.input == .demo ? .orange : .mint)
                    .frame(width: 7, height: 7)
                Text(status).fontWeight(.medium)
                Text(monitor.current?.reading.channel ?? "—").foregroundStyle(.secondary)
                Spacer()
                if let sample {
                    if sample.id != monitor.current?.id { Text("履歴").foregroundStyle(.secondary) }
                    if sample.marked { Image(systemName: "bookmark.fill").foregroundStyle(.yellow) }
                } else if cursor != nil {
                    Text("欠測").foregroundStyle(.secondary)
                }
                if let time = sample?.date ?? cursor {
                    Text(time, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second().secondFraction(.fractional(1)))
                        .monospacedDigit()
                }
                Button("30 分履歴", systemImage: "clock.arrow.circlepath") { showTimeline.toggle() }
                    .disabled(monitor.current == nil)
                    .popover(isPresented: $showTimeline) {
                        TimelinePanel(monitor: monitor) { export(long: true) }
                    }
                    .help("直近 2 分のグラフから、30 分の履歴を開く")
                Divider().frame(height: 15).padding(.horizontal, 4)
                Button("印を付ける", systemImage: "bookmark") { monitor.mark() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!monitor.canMark)
                    .help("最新の測定点に印を付けます")
                Button("印を比較", systemImage: "chart.bar.xaxis") { showMarks.toggle() }
                    .help("印の前後で測定値の平均を比較")
                    .popover(isPresented: $showMarks) { Comparisons(history: monitor.history) }
                Button("CSV を保存", systemImage: "square.and.arrow.up") { export() }
                    .labelStyle(.iconOnly).padding(.leading, 6)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(monitor.current == nil)
                    .help("直近 2 分を CSV に保存")
            }
            .onHover { if $0 { cursor = nil } }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            Divider()
            HStack(spacing: 23) {
                ForEach(Metric.allCases, id: \.self) { metric in
                    if metric != .signal { Divider().frame(height: 46) }
                    MetricView(metric: metric, history: monitor.history, sample: sample, cursor: $cursor)
                }
            }
        }
        .padding(.horizontal, 34).padding(.bottom, 25).padding(.top, 28)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.58), .black.opacity(0.78)],
                                   startPoint: .top, endPoint: .bottom))
        .onChange(of: monitor.segment) { cursor = nil }
        .onChange(of: showMarks) { cursor = nil }
        .onHover { if !$0 { cursor = nil } }
        .alert("保存できませんでした", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("閉じる") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func export(long: Bool = false) {
        cursor = nil
        let demo = monitor.input == .demo
        let snapshot = long ? monitor.history.timeline.csv(isDemo: demo) : monitor.history.csv(isDemo: demo)
        if long { showTimeline = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "波庭" + (demo ? "-demo" : "") + (long ? "-30min" : "") + ".csv"
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do { try snapshot.write(to: url, atomically: true, encoding: .utf8) }
            catch { self.error = error.localizedDescription }
        }
    }
}

private enum Metric: String, CaseIterable {
    case signal = "受信強度"
    case noise = "ノイズ"
    case snr = "信号対雑音比"

    var tint: Color {
        switch self {
        case .signal: .mint
        case .noise: .orange
        case .snr: Color(red: 0.66, green: 0.66, blue: 1)
        }
    }

    func value(_ sample: Sample) -> Int? {
        switch self {
        case .signal: sample.reading.signal
        case .noise: sample.reading.noise
        case .snr: sample.reading.snr
        }
    }
}

private struct MetricView: View {
    let metric: Metric
    let history: History
    let sample: Sample?
    @Binding var cursor: Date?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(metric.rawValue).font(.system(size: 12)).foregroundStyle(metric.tint)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(sample.flatMap(metric.value).map(String.init) ?? "—")
                        .font(.system(size: 26, weight: .light, design: .rounded)).monospacedDigit()
                    Text(metric == .snr ? "dB" : "dBm").font(.caption).foregroundStyle(.secondary)
                }
            }.frame(minWidth: 84, alignment: .leading)
            GeometryReader { geo in
                let select: (CGFloat) -> Void = { x in
                    guard let end = history.samples.last?.date else { return }
                    let fraction = min(1, max(0, (x - 3) / max(1, geo.size.width - 6)))
                    let target = end.addingTimeInterval((fraction - 1) * History.span)
                    cursor = target
                }
                Canvas { context, size in
                    guard let end = history.samples.last?.date else { return }
                    let values = history.samples.compactMap(metric.value)
                    let low = Double(values.min() ?? 0)
                    let high = Double(values.max() ?? 0)
                    let span = max(14, high - low + 4)
                    var line = Path()
                    var connected = false
                    var highlight: CGPoint?
                    for row in history.samples {
                        let x = (1 + row.date.timeIntervalSince(end) / History.span) * (size.width - 6) + 3
                        if row.marked {
                            var tick = Path()
                            tick.move(to: CGPoint(x: x, y: 0))
                            tick.addLine(to: CGPoint(x: x, y: size.height))
                            context.stroke(tick, with: .color(.yellow),
                                           style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                        guard let n = metric.value(row) else { connected = false; continue }
                        let y = (0.5 - (Double(n) - (low + high) / 2) / span) * size.height
                        let point = CGPoint(x: x, y: y)
                        if connected && !row.followsGap { line.addLine(to: point) } else { line.move(to: point) }
                        connected = true
                        if row.id == sample?.id { highlight = point }
                    }
                    if let cursor {
                        let x = (1 + cursor.timeIntervalSince(end) / History.span) * (size.width - 6) + 3
                        var guide = Path()
                        guide.move(to: CGPoint(x: x, y: 0))
                        guide.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(guide, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    }
                    context.stroke(line, with: .color(metric.tint.opacity(0.8)), lineWidth: 1.3)
                    if let p = highlight {
                        context.fill(Path(ellipseIn: CGRect(x: p.x-2.5, y: p.y-2.5, width: 5, height: 5)),
                                     with: .color(metric.tint))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { select($0.location.x) })
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): select(p.x)
                    case .ended: cursor = nil
                    }
                }
            }.frame(height: 48)
        }.accessibilityElement(children: .combine)
    }
}


extension SampleDensity {
    var summary: String {
        String(format: "%d 件 · %.1f Hz · %.0f%%", count, actualHz, coverage * 100)
    }
}

private struct Comparisons: View {
    let history: History

    private func delta(_ number: Double?) -> String {
        number.map { String(format: "%+.1f", $0) } ?? "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("印の前後を比較").font(.headline)
            Text("印の前後 10 秒ずつの平均を比べ、後から前を引いた差を dB で表示します。")
            let marks = history.samples.filter(\.marked)
            if marks.isEmpty {
                Text("家電を使うタイミングで「印を付ける」を押すと、ここに結果が並びます。")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    Grid(horizontalSpacing: 20, verticalSpacing: 10) {
                        GridRow {
                            Text("時刻")
                            Text("受信強度")
                            Text("ノイズ")
                            Text("SNR")
                            Text("件数・実測頻度・充足率")
                        }.foregroundStyle(.secondary)
                        ForEach(marks.reversed()) { mark in
                            GridRow {
                                Text(mark.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second().secondFraction(.fractional(1)))
                                let result = history.comparison(at: mark)
                                Text(delta(result?.signal))
                                Text(delta(result?.noise))
                                Text(delta(result?.snr))
                                if let result {
                                    VStack(alignment: .leading) {
                                        Text("前  " + result.before.summary)
                                        Text("後  " + result.after.summary)
                                        if result.isSparse { Text("参考値").foregroundStyle(.orange) }
                                    }.font(.caption)
                                } else {
                                    Text("—")
                                }
                            }
                        }
                    }.monospacedDigit()
                }.frame(height: min(CGFloat(marks.count) * 64 + 34, 210))
                Text("設定頻度の 70% 未満は参考値です。前後 10 秒がそろわないときや中断・欠測があるときは「—」で表示します。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.padding(20).frame(width: 530)
    }
}
