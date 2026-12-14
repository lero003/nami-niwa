import SwiftUI
import GardenCore

struct TrialPrompt: View {
    let elapsed: Int
    let order: TrialOrder

    var body: some View {
        let phase = order.prompt(at: elapsed)
        let walking = phase.action == "歩行"
        HStack(spacing: 12) {
            Image(systemName: walking ? "figure.walk" : "figure.stand")
            Text(phase.action)
            Text("\(phase.remaining) 秒").monospacedDigit()
        }
        .font(.headline).foregroundStyle(walking ? .orange : .mint)
        .padding(.vertical, 9).padding(.horizontal, 16)
        .background(.black.opacity(0.7), in: Capsule())
    }
}

private enum LabPage: String, CaseIterable {
    case signal = "揺れ", network = "通信", bands = "帯域", trials = "比較実験"
}

struct Lab: View {
    let monitor: Monitor
    @State private var page = LabPage.signal
    @State private var selectedTrial: Date?
    @AppStorage("adaptiveLight") private var adaptiveLight = true
    @AppStorage("packetLight") private var packetLight = false
    @AppStorage("errorLight") private var errorLight = false

    private func text(_ value: Double?, _ unit: String = "", _ digits: Int = 1) -> String {
        guard let value, value.isFinite else { return "—" }
        return value.formatted(.number.precision(.fractionLength(digits))) + (unit.isEmpty ? "" : " " + unit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("電波の詳細").font(.title3.bold())
                Spacer()
                Text(monitor.input == .demo ? "合成データ" : monitor.current?.reading.channel ?? "未接続")
                    .foregroundStyle(.secondary)
            }
            Picker("表示", selection: $page) {
                ForEach(LabPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            if monitor.input == .live {
                Picker("読み出し", selection: Binding(get: { monitor.cadence }, set: monitor.changeCadence)) {
                    ForEach(History.Cadence.allCases, id: \.self) { Text("\($0.rawValue) Hz").tag($0) }
                }.pickerStyle(.segmented).disabled(monitor.trial.active)
            }
            Divider()
            switch page {
            case .signal: signal
            case .network: network
            case .bands: BandDetails(monitor: monitor)
            case .trials: trials
            }
        }
        .monospacedDigit().padding(20).frame(width: 444)
        .background(Color(red: 0.055, green: 0.075, blue: 0.11))
        .onAppear { if monitor.trial.active || !monitor.results.isEmpty { page = .trials } }
        .onChange(of: monitor.results.first?.id) { selectedTrial = nil }
    }

    private func note(_ title: String) -> some View {
        Text(title).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func pair(_ label: String, _ value: String, _ other: String, _ second: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value)
            Spacer(minLength: 15)
            Text(other).foregroundStyle(.secondary)
            Spacer()
            Text(second)
        }
    }

    private var signal: some View {
        let timing = monitor.history.timing
        return Group {
            Text("読み取りの実績 · 直近 10 秒").font(.headline)
            pair("平均間隔", text(timing.map { 1000 * $0.meanInterval }, "ms"),
                 "推定欠測", timing.map { "\($0.missed) 回" } ?? "—")
            pair("受信の変化", text(timing?.transitionsPerSecond, "回/秒", 2),
                 "同じ値の連続", text(timing?.unchanged, "秒", 2))
            Divider()
            if let v = monitor.variation {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow { Text("受信強度"); Text("直近 2 秒").foregroundStyle(.mint); Text("その前 20 秒") }
                        .font(.headline)
                    stats("標準偏差", text(v.recent.deviation, "dB", 2), text(v.reference.deviation, "dB", 2))
                    stats("中央値", text(v.recent.median, "dBm"), text(v.reference.median, "dBm"))
                    stats("MAD", text(v.recent.mad, "dB"), text(v.reference.mad, "dB"))
                    stats("変化回数", "\(v.recent.transitions) 回", "\(v.reference.transitions) 回")
                }.frame(maxWidth: .infinity)
                pair("平均の差", text(v.shift, "dB", 2), "直近の送受信", trafficLabel(v.recent))
            } else {
                note("連続した約 22 秒分の測定を待っています。頻度変更や中断後は新しい区間で計算します。")
            }
            Toggle("受信の揺れで照らす", isOn: $adaptiveLight)
            note("送受信の括弧内は集計できた時間の割合です。MAD は中央値からのずれの中央値です。回数は区間内で値が変わった回数です。OS が同じ値を返しても欠測には数えません。")
        }
    }

    private func stats(_ title: String, _ a: String, _ b: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            Text(a)
            Text(b)
        }
    }

    private var network: some View {
        @Bindable var model = monitor
        let link = monitor.current?.reading.link
        let flow = monitor.current?.flow
        return Group {
            pair("接続規格", link?.phy ?? "—", "幅", link?.width.map { "\($0) MHz" } ?? "—")
            pair("送信レート", text(link?.rate, "Mbps"), "送信電力", link?.power.map { "\($0) mW" } ?? "—")
            if monitor.input == .live {
                note("接続変更通知　" + monitor.notificationStatus)
                Toggle("この Mac の通信量を集計する", isOn: $model.measureTraffic)
                    .disabled(monitor.trial.active)
                note("Mac の対応帯域  \(monitor.bands ?? "—")　現在の接続先は右上に表示")
            }
            Divider()
            Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow { Text("この Mac"); Text("受信").foregroundStyle(.mint); Text("送信").foregroundStyle(.orange) }
                    .font(.headline)
                stats("通信量", text(flow.map { $0.rx/1000 }, "kB/s"), text(flow.map { $0.tx/1000 }, "kB/s"))
                stats("パケット", text(flow?.packetsIn, "/秒"), text(flow?.packetsOut, "/秒"))
                stats("エラー", flow.map { "\($0.errorsIn)" } ?? "—", flow.map { "\($0.errorsOut)" } ?? "—")
                stats("入力ドロップ", flow.map { "\($0.drops)" } ?? "—", "—")
            }.frame(maxWidth: .infinity)
            note("通信の演出は星環・波紋・光跡で使えます。つながりの揺れはノイズに反応します。")
            Toggle("パケット数に合わせて光の筋を流す", isOn: $packetLight)
            Toggle("エラーや入力ドロップの増加を火花で表す", isOn: $errorLight)
            note("エラーとドロップは前回からの増分です。無線の再送や干渉の原因は特定できません。送信電力とレートは OS の報告値です。")
        }
    }

    @ViewBuilder private var trials: some View {
        @Bindable var model = monitor
        Picker("順序", selection: $model.order) {
            ForEach(TrialOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).disabled(monitor.trial.active)
        HStack {
            if case .running(_, let elapsed) = monitor.trial {
                TrialPrompt(elapsed: elapsed, order: monitor.order)
            } else {
                Text("10 秒 → 準備 4 秒 → 10 秒").foregroundStyle(.secondary)
            }
            Spacer()
            Button(monitor.trial.active ? "中止" : "24 秒の実験を開始") { monitor.toggleTrial() }
                .disabled(!monitor.trial.active && (monitor.input == .demo || monitor.paused || monitor.history.interrupted || monitor.current == nil))
        }
        if monitor.trial == .interrupted { note("測定が途切れたため、この試行は集計から外しました。") }
        if monitor.input == .demo { note("実測に切り替えると試せます。") }
        if let last = monitor.results.first(where: { $0.id == selectedTrial }) ?? monitor.results.first {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 5) {
                GridRow { Text(last.id, format: .dateTime.hour().minute().second()); Text("揺れ"); Text("平均受信"); Text("送受信") }.foregroundStyle(.secondary)
                result(last.order.first, last.first)
                result(last.order.second, last.second)
            }.frame(maxWidth: .infinity)
            HStack {
                Text("試行を選択（最大 12 件）").font(.headline)
                Spacer()
                Text(last.channel).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(monitor.results) { record in
                        Button {
                            selectedTrial = record.id
                        } label: {
                            HStack {
                                Text(record.id, format: .dateTime.hour().minute().second())
                                Text(record.order.rawValue)
                                Text("\(record.cadence.rawValue) Hz").foregroundStyle(.secondary)
                                Spacer()
                                Text(text(record.first.deviation, "", 2) + " → " + text(record.second.deviation, "dB", 2))
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(record.id == last.id ? Color.mint : .white)
                        .accessibilityAddTraits(record.id == last.id ? .isSelected : [])
                        .help(record.channel)
                    }
                }
            }.frame(height: min(98, CGFloat(monitor.results.count) * 24))
        }
        note("揺れは受信強度の標準偏差です。静止・歩行は実験の指示です。順序を変えて繰り返し、通信量が違う場合や、両区間で静止した場合とも比べてください。")
    }

    private func trafficLabel(_ stats: SignalStats) -> String {
        guard let speed = stats.traffic else { return "—" }
        return text(speed/1000, "kB/s") + " (" + stats.trafficCoverage.formatted(.percent.precision(.fractionLength(0))) + ")"
    }

    private func result(_ name: String, _ stats: SignalStats) -> some View {
        GridRow {
            Text(name)
            Text(text(stats.deviation, "dB", 2))
            Text(text(stats.mean, "dBm"))
            Text(trafficLabel(stats)).help("括弧内は通信量を集計できた時間の割合です。")
        }
    }
}
