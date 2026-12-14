import GardenCore
import SwiftUI

enum ParticleStyle: String, CaseIterable {
    case links = "つながり", orbit = "星環", ripples = "波紋", trails = "光跡"
}

extension RadioBand {
    var tint: Color {
        switch self {
        case .low: Color(red: 1, green: 0.7, blue: 0.3)
        case .five: Color(red: 0.19, green: 0.88, blue: 1)
        case .six: Color(red: 0.83, green: 0.52, blue: 1)
        }
    }
}

struct BandLegend: View {
    let field: BandField

    var body: some View {
        HStack(spacing: 22) {
            if field.layers.isEmpty { Text("帯域情報なし") }
            ForEach(field.layers) { layer in
                HStack(spacing: 6) {
                    Circle().fill(layer.band.tint).frame(width: 6, height: 6)
                        .shadow(color: layer.band.tint, radius: 3)
                    Text(layer.band.label).foregroundStyle(layer.band.tint)
                    Text(layer.source.rawValue).foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(.black.opacity(0.5), in: Capsule())
        .help("色は帯域、輪の向きは演出です。各帯域の色は右上のスライダーで確認できます。")
    }
}

struct BandKey: View {
    let style: ParticleStyle

    var body: some View {
        if style == .links {
            Text("白はこの Mac、青緑は接続先。小さな光は周辺の Wi-Fi の記録で、色や位置は演出です。")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("帯域の色見本（記録のある輪だけが光ります）").font(.caption)
            HStack {
                ForEach(RadioBand.allCases, id: \.self) { band in
                    Label(band.label, systemImage: "circle.fill")
                        .foregroundStyle(band.tint).frame(maxWidth: .infinity)
                }
            }.font(.callout)
        }
        Text("追加のスキャンは行いません。記録の時刻は不明です。光の向きや距離は演出です。")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct BandDetails: View {
    let monitor: Monitor
    @AppStorage("includeCachedBands") private var includeCachedBands = true

    var body: some View {
        if monitor.input == .demo {
            Text("デモはすべて合成です。グラフは 2.4 GHz の合成値を表示します。").fixedSize(horizontal: false, vertical: true)
        } else {
            Toggle("周辺記録を表示", isOn: $includeCachedBands)
            Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 10) {
                GridRow {
                    Text("帯域")
                    Text("接続中")
                    Text("周辺記録")
                    Text("記録の最大値")
                }.foregroundStyle(.secondary)
                ForEach(RadioBand.allCases, id: \.self) { band in
                    let r = monitor.current?.reading
                    let stats = includeCachedBands ? monitor.cache?.values[band] : nil
                    GridRow {
                        Text(band.label).foregroundStyle(band.tint).gridColumnAlignment(.leading)
                        Text(r.flatMap { $0.band == band ? "\($0.signal) dBm" : nil } ?? "—")
                        Text(stats.map { "\($0.count) 件" } ?? "—")
                        Text(stats.map { "\($0.strongest) dBm" } ?? "—")
                    }
                }
            }.frame(maxWidth: .infinity)
            if includeCachedBands && monitor.cacheStatus != .available {
                Text(monitor.cacheStatus.rawValue + "。周辺記録は「つながり」「星環」で利用できます。")
            }
            if includeCachedBands, let readAt = monitor.cacheReadAt {
                Text("波庭の読み出し　\(readAt.formatted(date: .omitted, time: .standard))")
                    .font(.callout).monospacedDigit()
            }
            Text("つながりは受信の強い順に最大 24 件、星環は帯域ごとの最大値を使います。記録には接続先も含まれる場合があります。")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Text("有効時は約 10 秒ごとに既存の記録を読みます。測定時刻は不明です。追加のスキャンや名前・識別子の読み取りは行いません。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
