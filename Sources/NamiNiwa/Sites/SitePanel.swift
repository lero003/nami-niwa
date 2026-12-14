import SwiftUI
import GardenCore
import UniformTypeIdentifiers

struct SitePanel: View {
    @Bindable var session: SiteSession
    let monitor: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var help = false
    @State private var confirmExample = false
    @State private var confirmClear = false

    var body: some View {
        let available = NSApp.mainWindow?.screen?.visibleFrame.size ?? CGSize(width: 1000, height: 800)
        ScrollView([.horizontal, .vertical]) {
            content
        }
        .frame(width: min(860, available.width - 40), height: min(650, available.height - 100))
        .background(Color(red: 0.034, green: 0.047, blue: 0.076))
        .preferredColorScheme(.dark)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                Label("2 地点の比較", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.title2.bold())
                if session.example { Text("合成デモ").foregroundStyle(.orange) }
                if session.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("測り方", systemImage: "questionmark.circle") { help.toggle() }
                    .popover(isPresented: $help) { instructions }
                Button("比較 CSV", systemImage: "square.and.arrow.up") { export() }
                    .disabled(session.pair == nil)
                    .help("補正前の時刻と各地点の値・基準・差を保存します。参考値と欠測は空欄です。仮名と配置は含みません")
                Button("デモ") {
                    if session.example || (session.a.trace == nil && session.b.trace == nil) {
                        Task { await session.showExample() }
                    } else { confirmExample = true }
                }
                Button("クリア") { confirmClear = true }
                Button("閉じる") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 14) {
                station($session.a, second: false, tint: .mint)
                station($session.b, second: true, tint: .orange)
            }
            controls
            if let pair = session.pair {
                SitePlayback(session: session, pair: pair)
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "waveform.path.ecg").font(.largeTitle).foregroundStyle(.mint)
                    Text(session.issue ?? "A と B に各 Mac の生データ CSV を読み込んでください。")
                        .font(.headline)
                    Text("同じルーターに接続し、静止 10 秒を含む記録を各 Mac の ⌘S で保存します。")
                        .foregroundStyle(.secondary)
                    Text("同期の合図がある場合は両方の印を選び、「印で合わせる」に切り替えます。")
                        .foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .monospacedDigit().padding(22).frame(width: 860, height: 650, alignment: .top)
        .disabled(session.busy)
        .task { await session.begin() }
        .onDisappear { session.playing = false }
        .alert("CSV を処理できませんでした", isPresented: Binding(get: { session.problem != nil }, set: { if !$0 { session.problem = nil } })) {
            Button("閉じる") { session.problem = nil }
        } message: { Text(session.problem ?? "") }
        .confirmationDialog("読み込んだ記録をデモに置き換えますか？", isPresented: $confirmExample, titleVisibility: .visible) {
            Button("デモに切り替える") { Task { await session.showExample() } }
        }
        .confirmationDialog("比較画面の記録と配置を消しますか？ 元の CSV と観測中の履歴は残ります。", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("クリア", role: .destructive) { session.clear() }
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2 台で試す").font(.title3.bold())
            Text("① 同じ自宅ルーターにつなぎ、できれば帯域とチャンネルもそろえます。時計の自動設定を確認します。")
            Text("② 最初の 10 秒以上は静止。両方で同じ合図に印（⇧⌘M）を付けます。歩いたり、静止したままの回も試します。")
            Text("③ 2 分以内にそれぞれ ⌘S で保存。2 ファイルを 1 台に集めて A・B に読み込み、仮名を入力して点を配置します。")
            Text("④ 時計が合っていれば 「補正なし」で比較します。「印で合わせる」は選んだ 1 組の印の時刻差だけ B を移動します。操作の遅れや時計の進み方の差は残ります。")
            Text("⑤ 端末の置き場所を交換し、同じ条件で繰り返します。時差や波の位置から移動方向は特定できません。")
            Text("仮名・配置・読み込んだ記録はメモリ内だけに置きます。クリアまたはアプリ終了で消えます。").foregroundStyle(.secondary)
        }.fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 390)
    }

    private func station(_ binding: Binding<Station>, second: Bool, tint: Color) -> some View {
        let site = binding.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(site.tag).font(.headline).foregroundStyle(tint)
                TextField("場所の仮名", text: binding.name).textFieldStyle(.plain).font(.headline)
                    .frame(maxWidth: 110).help("この比較で使う場所の仮名")
                if let trace = site.trace {
                    Text(trace.isDemo ? "合成" : "実測").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("この Mac") {
                    let snapshot = monitor.history
                    let demo = monitor.input == .demo
                    Task {
                        await session.load(second: second) {
                            try SiteTrace(csv: snapshot.csv(isDemo: demo))
                        }
                    }
                }.disabled(monitor.history.samples.count < 2)
                    .help("メイン画面の直近 2 分をこの地点に取り込みます")
                Button("CSV を開く", systemImage: "folder") { chooseFile(second: second) }
            }
            if let trace = site.trace {
                HStack {
                    Text(trace.channel).lineLimit(1)
                    Spacer()
                    Text(trace.medianIntervalMS.map { "間隔 \($0) ms" } ?? "間隔 —")
                    Text("中断 \(trace.breaks) 回")
                }.foregroundStyle(.secondary).font(.callout)
                HStack {
                    Text(trace.start, format: .dateTime.month().day().hour().minute().second())
                    Text("–")
                    Text(trace.end, format: .dateTime.hour().minute().second())
                    Spacer()
                    if trace.marks.isEmpty { Text("印なし").foregroundStyle(.secondary) }
                    else {
                        Picker("印", selection: Binding(get: { binding.wrappedValue.mark }, set: { value in
                            binding.wrappedValue.mark = value
                            if session.align { session.recalculate() }
                        })) {
                            ForEach(trace.marks.indices, id: \.self) { i in
                                Text("#\(i+1)  " + trace.marks[i].formatted(date: .omitted, time: .standard)).tag(i)
                            }
                        }.frame(width: 145)
                    }
                }.font(.callout)
            } else {
                Text("⌘S の CSV またはこの Mac の履歴を選択").foregroundStyle(.secondary)
            }
        }
        .padding(13).frame(maxWidth: .infinity, minHeight: 106, alignment: .topLeading)
        .background(tint.opacity(0.06), in: .rect(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(tint.opacity(0.24)))
    }

    private var controls: some View {
        let hasMarks = session.a.trace?.marks.isEmpty == false && session.b.trace?.marks.isEmpty == false
        return HStack(spacing: 14) {
            Picker("指標", selection: Binding(get: { session.metric }, set: { value in
                let index = session.position
                session.metric = value
                session.recalculate()
                if let pair = session.pair { session.position = min(index,Double(pair.count-1)) }
            })) {
                ForEach(SiteMetric.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 222)
            Picker("時刻", selection: Binding(get: { session.align }, set: {
                session.align = $0
                session.recalculate()
            })) {
                Text("補正なし").tag(false)
                Text("印で合わせる").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 215)
                .disabled(!hasMarks)
                .help("比較には UTC を使い、画面にはこの Mac の現地時刻を表示します")
            if let pair = session.pair {
                Text(String(format: "B 補正 %+.3f 秒", Double(pair.offsetMS)/1000))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let a = session.a.trace, let b = session.b.trace, a.channel != b.channel {
                Text("チャンネルが異なります").foregroundStyle(.orange)
            } else if let pair = session.pair {
                Text("両地点で充足率 70% 以上  \(pair.commonCount) / \(pair.count) 秒").foregroundStyle(.secondary)
            }
        }.font(.callout)
    }

    private func export() {
        guard let pair = session.pair else { return }
        session.playing = false
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "波庭-2地点-" + pair.metric.rawValue + (pair.isDemo ? "-demo" : "") + ".csv"
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do { try pair.csv().write(to: url, atomically: true, encoding: .utf8) }
            catch { session.problem = error.localizedDescription }
        }
    }

    private func chooseFile(second: Bool) {
        session.playing = false
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.message = "波庭の生データ CSV（⌘S）を選択"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { await session.load(second: second) { try SiteSession.readFile(url) } }
        }
    }
}
