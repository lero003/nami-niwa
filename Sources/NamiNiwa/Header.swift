import GardenCore
import SwiftUI

struct Header: View {
    let monitor: Monitor
    @Binding var palette: Int
    @Binding var trails: Bool
    @Binding var sensitivity: Sensitivity
    @Binding var localized: Bool
    let reset: () -> Void
    let zen: () -> Void
    @State private var showInfo = false
    @State private var showLab = false
    @State private var showStyle = false

    var body: some View {
        HStack(spacing: 12) {
            WaveMark().frame(width: 38, height: 30)
            Text("波庭").font(.system(size: 24, weight: .medium, design: .serif)).tracking(4)
            Text("NAMINIWA").font(.system(size: 10, weight: .medium)).tracking(2.4)
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            Button("実験", systemImage: "waveform.path.ecg") { showLab.toggle() }
                .buttonStyle(.plain)
                .foregroundStyle(monitor.trial.active ? Color.mint : .white)
                .help("電波の実験室")
                .popover(isPresented: $showLab) { Lab(monitor: monitor) }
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
                        ResponseMeter(history: monitor.history, sensitivity: sensitivity)
                        Divider()
                        Picker("揺れ", selection: $localized) {
                            Text("局所").tag(true)
                            Text("全体").tag(false)
                        }.pickerStyle(.segmented)
                        if localized {
                            Text("受信はルーター側、ノイズは Mac 側。上昇は手前、低下は奥。位置と広がりは演出です。")
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                        Picker("粒子", selection: $trails) {
                            Text("波紋").tag(false)
                            Text("光跡").tag(true)
                        }.pickerStyle(.segmented)
                        Picker("配色", selection: $palette) {
                            Text("薄明").tag(0)
                            Text("深海").tag(1)
                            Text("花霞").tag(2)
                        }.pickerStyle(.segmented)
                        Divider()
                        Text("画面をドラッグすると視点が動きます。").font(.callout)
                        Button("視点を戻す", action: reset)
                    }.padding(20).frame(width: 334)
                }
            tool("info.circle", "波庭の見方") { showInfo.toggle() }
                .popover(isPresented: $showInfo) { Guide() }
            tool("arrow.up.left.and.arrow.down.right", "全画面で観賞  ⌘F", action: zen)
                .keyboardShortcut("f", modifiers: .command)
        }
        .overlay {
            HStack(spacing: 2) {
                ForEach(Input.allCases, id: \.self) { mode in
                    Button {
                        monitor.select(mode)
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 65, height: 28)
                            .background(.white.opacity(monitor.input == mode ? 0.16 : 0), in: Capsule())
                            .foregroundStyle(.white.opacity(monitor.input == mode ? 1 : 0.65))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(monitor.input == mode ? .isSelected : [])
                }
            }
            .padding(3).background(.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 0.8))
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
            Text("波庭の見方").font(.title2.bold())
            Text("実測では、この Mac が接続している Wi-Fi の受信強度とノイズを約 0.25 秒ごとに読みます。感度は粒子の反応を調整します。デモは合成データです。")
            Text("波紋では信号が強いほど光が明るく、ノイズが高いほど粒が散ります。急な変化で波が膨らみます。光跡ではノイズと変化が尾の広がりになります。")
            Text("「局所」では受信強度とノイズの変化が別々の場所から広がります。大きな差ほど波が高く、遠くまで届きます。方角、距離、生き物の動きや干渉の原因は特定できません。")
            Divider()
            Text("家電を使うときに印を付け、「印を比較」で前後の平均値を比べてみましょう。SNR は信号とノイズの差です。")
            Text("ドラッグで視点を変更。ダブルクリックで観賞を切り替え、Esc で戻ります。")
            Text("直近 2 分をメモリに保持し、CSV 保存時だけ書き出します。実測とデモの切り替え、切断、チャンネル変更で履歴がリセットされます。")
                .foregroundStyle(.secondary)
        }
        .font(.body).lineSpacing(3).padding(22).frame(width: 365)
    }
}

private struct ResponseMeter: View {
    let history: History
    let sensitivity: Sensitivity

    var body: some View {
        let end = history.samples.last?.date ?? .distantPast
        let recent = history.samples.reversed().prefix { end.timeIntervalSince($0.date) < 1 }
        let signal = recent.compactMap(\.signalStep).max()
        let noise = recent.compactMap(\.noiseStep).max()
        let response = history.samples.last?.response(sensitivity) ?? 0
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("直近 1 秒")
                Spacer()
                Text("受信 \(signal.map(String.init) ?? "—") dB")
                Text("ノイズ \(noise.map(String.init) ?? "—") dB")
            }.font(.caption).monospacedDigit()
            ProgressView(value: response)
                .tint(.mint)
                .accessibilityLabel("粒子の反応")
                .animation(.easeOut(duration: 0.15), value: response)
        }
        .help("直近 1 秒の隣り合う測定値の最大差と、感度を反映した粒子の反応です。")
    }
}
