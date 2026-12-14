import GardenCore
import SwiftUI

struct Header: View {
    let monitor: Monitor
    @Binding var palette: Int
    @Binding var style: ParticleStyle
    @Binding var sensitivity: Sensitivity
    @Binding var localized: Bool
    let reset: () -> Void
    let zen: () -> Void
    @State private var showInfo = false
    @AppStorage("includeCachedBands") private var expanded = true
    @AppStorage("lowPower") private var lowPower = false
    @State private var showStyle = false

    var body: some View {
        HStack(spacing: 9) {
            WaveMark().frame(width: 38, height: 30)
            Text("波庭").font(.system(size: 24, weight: .medium, design: .serif)).tracking(4)
            Text("NAMINIWA").font(.system(size: 10, weight: .medium)).tracking(2.4)
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            tool(monitor.paused ? "play.fill" : "pause.fill", monitor.paused ? "再開" : "一時停止") {
                monitor.paused.toggle()
            }
            .keyboardShortcut(.space, modifiers: [])
            tool("slider.horizontal.3", "感度・光と視点") { showStyle.toggle() }
                .popover(isPresented: $showStyle) {
                    VStack(alignment: .leading, spacing: 11) {
                        Text("感度・光と視点").font(.headline)
                        Picker("感度", selection: $sensitivity) {
                            Text("標準").tag(Sensitivity.standard)
                            Text("高感度").tag(Sensitivity.high)
                            Text("最大").tag(Sensitivity.maximum)
                        }.pickerStyle(.segmented)
                        Text(sensitivity == .standard ? "2 dB 以上の変化でゆっくり反応します。"
                             : sensitivity == .high ? "1 dB の変化から粒子が反応します。"
                             : "1 dB の揺れも大きく光ります。")
                            .font(.callout)
                        ResponseMeter(history: monitor.history, sensitivity: sensitivity, noiseOnly: style == .links)
                        Divider()
                        Picker("揺れ", selection: $localized) {
                            Text("局所").tag(true)
                            Text("全体").tag(false)
                        }.pickerStyle(.segmented)
                        if localized {
                            Text(style == .links ? "Mac で受けたノイズが変わると、波の途中に揺れが広がります。" : "受信やノイズが変わると、光の中に波が走ります。")
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        Picker("粒子", selection: $style) {
                            ForEach(ParticleStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        if style == .orbit || style == .links {
                            BandKey(style: style)
                        } else {
                            Picker("配色", selection: $palette) {
                                Text("薄明").tag(0)
                                Text("深海").tag(1)
                                Text("花霞").tag(2)
                            }.pickerStyle(.segmented)
                        }
                        Divider()
                        Toggle("省電力描画（15 fps）", isOn: $lowPower)
                        Button("視点を戻す", action: reset)
                    }.padding(20).frame(width: 368)
                }
            tool("info.circle", "波庭の見方") { showInfo.toggle() }
                .popover(isPresented: $showInfo) { Guide() }
            tool("arrow.up.left.and.arrow.down.right", "全画面で観賞  ⌘F", action: zen)
                .keyboardShortcut("f", modifiers: .command)
        }
        .overlay {
            if style == .links || style == .orbit {
                HStack(spacing: 2) {
                    ForEach([false,true], id: \.self) { all in
                        Button {
                            expanded = all
                        } label: {
                            Text(all ? "周辺も表示" : "ルーターのみ")
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 106, height: 30)
                                .foregroundStyle(expanded == all ? .white : .white.opacity(0.65))
                                .background(.white.opacity(expanded == all ? 0.16 : 0), in: Capsule())
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(expanded == all ? .isSelected : [])
                    }
                }
                .padding(3).background(.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 0.8))
            }
        }
        .padding(.horizontal, 32).padding(.vertical, 18)
    }

    private func tool(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 15, weight: .medium))
            .buttonStyle(.plain)
            .frame(width: 28, height: 30)
            .help(title)
    }
}

private struct WaveMark: View {
    var body: some View {
        Canvas { context, size in
            for strand in 0..<5 {
                var path = Path()
                for index in 0...48 {
                    let u = Double(index) / 48
                    let y = 0.5 + (Double(strand)-2)*0.09 + 0.21*sin(u*6.28+Double(strand)*0.55)
                    let point = CGPoint(x: u*size.width, y: y*size.height)
                    if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .linearGradient(Gradient(colors: [.mint, .cyan, .indigo, .orange]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 1.3)
            }
        }
    }
}

private struct Guide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("クラゲを眺める代わりに、\nWi-Fiの電波を眺めよう。").font(.title3.bold())
            Text("白い点がこの Mac、青緑の点が接続先です。ふたつを結ぶ光の帯は、受信の強さに合わせてふくらんだり、細くなったり。揺れが続くと光がにじみ、ノイズが変わると波が立ちます。")
            Text("「周辺も表示」の小さな光は、macOS に残る Wi-Fi の記録です。古い記録や接続先も含み、端末の台数や通信相手は分かりません。")
            Text("周辺の光の色や配置は演出です。Mac だけでは途中の干渉やその原因は分かりません。")
            Divider()
            Text("ドラッグで視点を変え、ダブルクリックで全画面へ。Esc で戻ります。右上のスライダーから星環や光跡にも切り替えられます。")
            Text("数値や比較は右下の「データ」から。デモは合成です。実測とデモを切り替えると観測履歴がリセットされます。")
                .foregroundStyle(.secondary)
        }
        .font(.body).lineSpacing(3).padding(22).frame(width: 365)
    }
}

private struct ResponseMeter: View {
    let history: History
    let sensitivity: Sensitivity
    let noiseOnly: Bool

    var body: some View {
        let end = history.samples.last?.date ?? .distantPast
        let recent = history.samples.reversed().prefix { !$0.followsGap && end.timeIntervalSince($0.date) < 1 }
        let signal = recent.compactMap(\.signalStep).max()
        let noise = recent.compactMap(\.noiseStep).max()
        let response = noiseOnly ? Double(history.noiseResponse(sensitivity)) : history.samples.last?.response(sensitivity) ?? 0
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("直近 1 秒の最大差")
                Spacer()
                Text("受信 \(signal.map(String.init) ?? "—") dB")
                Text("ノイズ \(noise.map(String.init) ?? "—") dB")
            }.font(.caption).monospacedDigit()
            ProgressView(value: response)
                .tint(.mint)
                .accessibilityLabel(noiseOnly ? "ノイズによる波の強さ" : "粒子の反応")
                .animation(.easeOut(duration: 0.15), value: response)
        }
        .help("直近 1 秒の隣り合う測定値の最大差と、感度を反映した波の強さです。つながりではノイズだけが波を立てます。")
    }
}
