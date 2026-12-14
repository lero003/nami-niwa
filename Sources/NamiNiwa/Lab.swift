import SwiftUI
import GardenCore

struct TrialPrompt: View {
    let elapsed: Int
    var body: some View {
        let resting = elapsed < 10
        let walking = elapsed >= 14
        let title = resting ? "静止してください" : walking ? "歩いてみてください" : "歩く準備"
        let end = resting ? 10 : walking ? 24 : 14
        HStack(spacing: 12) {
            Image(systemName: walking ? "figure.walk" : "figure.stand")
            Text(title)
            Text("\(end - elapsed) 秒").monospacedDigit()
        }
        .font(.headline).foregroundStyle(walking ? .orange : .mint)
        .padding(.vertical, 9).padding(.horizontal, 16)
        .background(.black.opacity(0.7), in: Capsule())
    }
}

struct Lab: View {
    let monitor: Monitor
    @AppStorage("adaptiveLight") private var adaptiveLight = true

    private func text(_ value: Double?, _ unit: String, digits: Int = 1) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(digits))) + " " + unit
    }

    private func traffic(_ stats: SignalStats?) -> String {
        text(stats?.traffic.map { $0/1000 }, "kB/s")
    }

    var body: some View {
        let link = monitor.current?.reading.link
        let variation = monitor.variation
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("電波の実験室").font(.title3.bold())
                Spacer()
                Text(monitor.input == .demo ? "合成データ" : monitor.current?.reading.channel ?? "未接続")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("接続規格")
                    Text(link?.phy ?? "—")
                    Text("幅")
                    Text(link?.width.map { "\($0) MHz" } ?? "—")
                }
                GridRow {
                    Text("送信レート")
                    Text(text(link?.rate, "Mbps"))
                    Text("送信電力")
                    Text(link?.power.map { "\($0) mW" } ?? "—")
                }
            }.monospacedDigit()
            if monitor.input == .live {
                Text("対応帯域  \(monitor.bands ?? "—")　接続中の帯域のみ観測")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Text("受信強度の揺れ").font(.headline)
            if let v = variation {
                HStack {
                    Text("直近 2 秒  " + text(v.recent.deviation, "dB", digits: 2)).foregroundStyle(.mint)
                    Spacer()
                    Text("その前 20 秒  " + text(v.reference.deviation, "dB", digits: 2))
                }.monospacedDigit()
                HStack {
                    Text("平均の差  " + text(v.shift, "dB", digits: 2))
                    Spacer()
                    Text("送受信  " + traffic(v.recent))
                }.monospacedDigit()
            } else {
                Text("連続した約 22 秒分の測定を待っています。").foregroundStyle(.secondary)
            }
            Toggle("普段より揺れや平均のずれが大きいとき、中央に青白い光を加える", isOn: $adaptiveLight)
                .font(.callout)
            Divider()
            trialView
            Text("揺れは受信強度の標準偏差です。通信量や周囲の電波でも変わるため、人の動きとは断定できません。送信電力とレートは OS の報告値です。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(width: 418)
    }

    @ViewBuilder private var trialView: some View {
        HStack {
            Text("静止と歩行を比べる").font(.headline)
            Spacer()
            Button(monitor.trial.active ? "中止" : "24 秒の実験を開始") {
                monitor.toggleTrial()
            }
            .disabled(!monitor.trial.active && (monitor.input == .demo || monitor.paused || monitor.current == nil))
        }
        switch monitor.trial {
        case .ready:
            Text(monitor.input == .demo ? "実測に切り替えると試せます。" :
                 "最初の 10 秒は静止。4 秒の準備の後、Mac とルーターの間を 10 秒間歩いてみてください。")
                .fixedSize(horizontal: false, vertical: true)
        case .running(_, let elapsed):
            TrialPrompt(elapsed: elapsed)
            ProgressView(value: Double(elapsed), total: 24)
        case .interrupted:
            Text("測定が途切れました。もう一度お試しください。")
        case .finished(let first, let second):
            Grid(alignment: .trailing, horizontalSpacing: 15, verticalSpacing: 5) {
                GridRow { Text("区間"); Text("揺れ"); Text("平均受信"); Text("送受信") }
                    .foregroundStyle(.secondary)
                result("静止", first)
                result("歩行", second)
            }.monospacedDigit()
        }
    }

    private func result(_ name: String, _ stats: SignalStats) -> some View {
        GridRow {
            Text(name)
            Text(text(stats.deviation, "dB", digits: 2))
            Text(text(stats.mean, "dBm"))
            Text(traffic(stats))
        }
    }
}
