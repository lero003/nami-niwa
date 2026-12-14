import SwiftUI

struct GardenControls: View {
    let monitor: Monitor
    let sites: SiteSession
    let nearbyCount: Int?
    @Binding var showData: Bool
    @State private var showLab = false
    @State private var showSites = false

    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) {
                ForEach(Input.allCases, id: \.self) { mode in
                    Button {
                        monitor.select(mode)
                    } label: {
                        HStack(spacing: 6) {
                            if monitor.input == mode {
                                Circle().fill(mode == .live ? Color.mint : .orange).frame(width: 5, height: 5)
                            }
                            Text(mode.rawValue)
                        }
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(.white.opacity(monitor.input == mode ? 0.10 : 0), in: Capsule())
                        .foregroundStyle(.white.opacity(monitor.input == mode ? 1 : 0.57))
                        .contentShape(Capsule())
                    }
                    .accessibilityAddTraits(monitor.input == mode ? .isSelected : [])
                }
            }
            if monitor.paused { Text("一時停止中").foregroundStyle(.secondary) }
            if monitor.input == .demo { Text("合成データ").foregroundStyle(.secondary) }
            if let nearbyCount, monitor.current != nil {
                Text(monitor.input == .demo ? "合成の光 \(nearbyCount) 点" :
                     monitor.cacheStatus == .available ? "周辺記録 \(nearbyCount) 点" : monitor.cacheStatus.rawValue)
                    .foregroundStyle(.secondary)
                    .help("Wi-Fi の記録 1 件につき 1 点、最大 24 点。接続先も含む場合があります。端末の台数は分かりません。")
            }
            if monitor.current != nil && monitor.current?.reading.noise == nil {
                Text("ノイズ未取得").foregroundStyle(.secondary)
            }
            Spacer()
            if showData {
                Button("2 地点", systemImage: "chart.xyaxis.line") { showSites = true }
                    .help("2 台の Mac の CSV を比較")
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(monitor.trial.active)
                    .sheet(isPresented: $showSites) { SitePanel(session: sites, monitor: monitor) }
                Button("詳細", systemImage: "waveform.path.ecg") { showLab.toggle() }
                    .foregroundStyle(monitor.trial.active ? Color.mint : .white)
                    .popover(isPresented: $showLab) { Lab(monitor: monitor) }
            }
            Button(showData ? "データを隠す" : "データ", systemImage: showData ? "chevron.down" : "chart.bar") {
                showData.toggle()
            }
            .keyboardShortcut("d", modifiers: [.command,.shift])
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 32).padding(.top, 10).padding(.bottom, showData ? 0 : 23)
    }
}
