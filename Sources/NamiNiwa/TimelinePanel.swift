import SwiftUI
import GardenCore

struct TimelinePanel: View {
    let monitor: Monitor
    let export: () -> Void
    @State private var selected: Int?

    private var rows: [Second] { monitor.history.timeline.seconds }

    var body: some View {
        let end = rows.last?.id
        let focus = selected ?? end
        let row = rows.last { $0.id == focus }
        let marked = rows.filter { !$0.marks.isEmpty }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("30 分履歴").font(.title3.bold())
                Text(monitor.input == .demo ? "デモ" : "1 秒ごとの集計").foregroundStyle(.secondary)
                Spacer()
                Button("CSV を保存", systemImage: "square.and.arrow.up", action: export)
                    .disabled(rows.isEmpty)
            }
            HStack {
                if let focus, !rows.isEmpty {
                    Text(Date(timeIntervalSince1970: Double(focus)), format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                } else { Text("—") }
                if let row, !row.marks.isEmpty {
                    Label("\(row.marks.count) 件", systemImage: "bookmark.fill").foregroundStyle(.yellow)
                }
                Spacer()
                Menu("印に移動") {
                    ForEach(marked.reversed()) { markedRow in
                        Button(markedRow.date.formatted(date: .omitted, time: .standard)) { selected = markedRow.id }
                    }
                }.fixedSize().disabled(marked.isEmpty)
                Button("5 分前") { selected = monitor.history.timeline.fiveMinutesAgo }
                    .disabled(monitor.history.timeline.fiveMinutesAgo == nil)
                Button("最新") { selected = nil }.disabled(rows.isEmpty)
            }
            if let focus, !rows.isEmpty {
                TimelineGraph(rows: rows, focus: focus, selected: $selected)
            } else {
                Text("履歴を待っています").frame(maxWidth: .infinity).frame(height: 110)
            }
            HStack {
                Text("30 分前"); Spacer(); Text("20 分前"); Spacer(); Text("10 分前"); Spacer(); Text("現在")
            }.foregroundStyle(.secondary).font(.caption)
            Grid(alignment: .trailing, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text("指標"); Text("平均"); Text("最小"); Text("最大"); Text("有効件数")
                }.foregroundStyle(.secondary)
                summary("受信 · dBm", row?.signal, .mint)
                summary("ノイズ · dBm", row?.noise, .orange)
                summary("SNR · dB", row?.snr, Color(red: 0.66, green: 0.66, blue: 1))
            }.monospacedDigit().frame(maxWidth: .infinity)
            if row?.followsGap == true {
                Text("中断あり。この秒の集計は再開後の値だけです。").foregroundStyle(.orange)
            }
            Text(row == nil ? "この秒の記録はありません。" : "線は受信強度の平均、帯は最小〜最大です。ドラッグで時刻を選べます。")
                .foregroundStyle(.secondary).font(.callout)
        }
        .frame(width: 504).padding(20)
        .background(Color(red: 0.055, green: 0.075, blue: 0.11))
        .onChange(of: end) {
            guard let end, let focus, focus >= end - Timeline.span + 1, focus <= end else {
                selected = nil
                return
            }
        }
    }

    private func summary(_ name: String, _ metric: Summary?, _ tint: Color) -> some View {
        GridRow {
            Text(name).foregroundStyle(tint).gridColumnAlignment(.leading)
            Text(metric?.mean.map { String(format: "%.1f", $0) } ?? "—")
            Text(metric?.minimum.map(String.init) ?? "—")
            Text(metric?.maximum.map(String.init) ?? "—")
            Text("\(metric?.count ?? 0)")
        }
    }
}

private struct TimelineGraph: View {
    let rows: [Second]
    let focus: Int
    @Binding var selected: Int?

    var body: some View {
        GeometryReader { geo in
            let end = rows.last?.id ?? 0
            let span = Double(Timeline.span - 1)
            Canvas { context, size in
                let center = Double((rows.compactMap(\.signal.maximum).max() ?? -50) +
                                    (rows.compactMap(\.signal.minimum).min() ?? -80))/2
                let extent = max(8, Double(rows.compactMap(\.signal.maximum).max() ?? -50) - center + 2)
                func y(_ number: Double) -> Double { size.height * (0.5 - (number-center)/(2*extent)) }
                func x(_ id: Int) -> Double { size.width * (1 - Double(end - id)/span) }
                var curve = Path(), band = Path(), marks = Path(), target = Path()
                var last: Int?
                for second in rows {
                    guard let mean = second.signal.mean, let lo = second.signal.minimum,
                          let hi = second.signal.maximum else { continue }
                    let p = CGPoint(x: x(second.id), y: y(mean))
                    if last == second.id - 1 && !second.followsGap { curve.addLine(to: p) }
                    else { curve.move(to: p) }
                    last = second.id
                    band.move(to: CGPoint(x: p.x, y: y(Double(lo)) + 0.6))
                    band.addLine(to: CGPoint(x: p.x, y: y(Double(hi)) - 0.6))
                    if !second.marks.isEmpty {
                        marks.move(to: CGPoint(x: p.x, y: 0))
                        marks.addLine(to: CGPoint(x: p.x, y: size.height))
                    }
                }
                context.stroke(band, with: .color(.mint.opacity(0.20)), lineWidth: 1)
                context.stroke(curve, with: .color(.mint), lineWidth: 1.2)
                context.stroke(marks, with: .color(.yellow), lineWidth: 1.3)
                target.move(to: CGPoint(x: x(focus), y: 0))
                target.addLine(to: CGPoint(x: x(focus), y: size.height))
                context.stroke(target, with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [3,3]))
            }
            .background(.black.opacity(0.4), in: .rect(cornerRadius: 6))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                let u = min(1, max(0, event.location.x / geo.size.width))
                selected = end - Int(((1 - u) * span).rounded())
            })
            .accessibilityLabel("30 分間の受信強度")
            .accessibilityAdjustableAction { direction in
                selected = min(end, max(end - Timeline.span + 1, focus + (direction == .increment ? 1 : -1)))
            }
        }.frame(height: 110)
    }
}
