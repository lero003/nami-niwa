import SwiftUI
import GardenCore

struct SitePlayback: View {
    @Bindable var session: SiteSession
    let pair: SiteComparison
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var index: Int { min(pair.count-1,max(0,Int(session.position))) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 20) {
                readout(session.a, pair.a, .mint)
                readout(session.b, pair.b, .orange)
            }
            ZStack {
                SiteWave(site: $session.a, tint: .mint, delta: pair.a.shift(at: index),
                         phase: reduceMotion ? 0 : session.position)
                SiteWave(site: $session.b, tint: .orange, delta: pair.b.shift(at: index),
                         phase: reduceMotion ? 0 : session.position)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.68)).clipShape(.rect(cornerRadius: 12))
            .overlay(alignment: .topLeading) {
                Text("手動配置  ·  A と B をドラッグ").font(.caption).foregroundStyle(.secondary).padding(10)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                Button("配置を戻す") { session.restorePoints() }
                    .buttonStyle(.plain).foregroundStyle(.secondary).font(.caption).padding(10)
            }
            HStack {
                Text("基準からの差  ·  dB").fontWeight(.medium)
                Spacer()
                Text("灰色は基準の 10 秒　点線は印　空白は欠測")
                    .foregroundStyle(.secondary)
            }.font(.callout)
            GeometryReader { geo in
                SitePlot(pair: pair, position: session.position)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { event in
                        session.playing = false
                        let fraction = (event.location.x - 36) / max(1, geo.size.width - 36)
                        session.position = max(0, min(Double(pair.count-1), floor(fraction * Double(pair.count))))
                    })
            }.frame(height: 88)
            HStack {
                Button(session.playing ? "停止" : "再生", systemImage: session.playing ? "pause.fill" : "play.fill") {
                    if !session.playing && index == pair.count-1 { session.position = 0 }
                    session.playing.toggle()
                }.frame(width: 78)
                Text(pair.start.addingTimeInterval(Double(index)), format: .dateTime.hour().minute().second())
                    .frame(width: 78)
                Slider(value: $session.position, in: 0...Double(pair.count-1), step: 1,
                       onEditingChanged: { if $0 { session.playing = false } })
                    .accessibilityLabel("比較する秒")
                Text("\(index+1) / \(pair.count) 秒").frame(minWidth: 84, alignment: .trailing)
            }
            Text("基準は両地点で毎秒 70% 以上そろう最初の 10 秒の中央値。輪は 1 秒平均の変化量を表します。位置や方向は演出です。")
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: session.playing) {
            guard session.playing else { return }
            let clock = ContinuousClock()
            let start = clock.now
            let origin = session.position
            while !Task.isCancelled && session.playing {
                let elapsed = start.duration(to: clock.now).components
                let time = origin + Double(elapsed.seconds) + Double(elapsed.attoseconds)/1e18
                session.position = min(Double(pair.count-1), time)
                if time >= Double(pair.count) { session.playing = false; return }
                do { try await Task.sleep(for: .milliseconds(reduceMotion ? 200 : 42)) }
                catch { return }
            }
        }
    }

    private func readout(_ site: Station, _ track: SiteComparison.Track, _ tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack {
                Text(site.tag).foregroundStyle(tint).bold()
                Text(String(site.name.prefix(10))).lineLimit(1)
                Spacer()
                if let current = track.values[index], let delta = track.shift(at: index) {
                    Text(String(format: "%.1f ", current) + pair.metric.unit)
                    Text(String(format: "%+.1f dB", delta)).foregroundStyle(tint).bold()
                } else { Text("欠測").foregroundStyle(.secondary) }
                Text(String(format: "基準 %.1f", track.baseline)).foregroundStyle(.secondary)
            }.font(.callout)
            let density = track.density[index]
            let sparse = density?.isSparse == true
            Text((sparse ? "参考値  " : "") + (density?.summary ?? "—"))
                .font(.caption).foregroundStyle(sparse ? Color.orange : .secondary)
        }.frame(maxWidth: .infinity)
    }
}

private struct SiteWave: View {
    @Binding var site: Station
    let tint: Color
    let delta: Double?
    let phase: Double
    @State private var origin: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let x = site.point.x * geo.size.width
            let y = site.point.y * geo.size.height
            if let delta {
                Canvas { context, size in
                    let amplitude = min(1,abs(delta)/7)
                    let radius = 53 + 113*sqrt(amplitude)
                    context.blendMode = .plusLighter
                    let area = CGRect(x: x-radius*1.3, y: y-radius, width: radius*2.6, height: radius*2)
                    context.fill(Path(ellipseIn: area), with: .radialGradient(
                        Gradient(colors: [tint.opacity(0.14+0.16*amplitude), .clear]),
                        center: CGPoint(x: x,y: y), startRadius: 0, endRadius: radius))
                    for ring in 0..<22 {
                        var path = Path()
                        let f = Double(ring)/22
                        let t = phase * 1.8 + f*5
                        for i in 0..<154 {
                            let a = (Double(i) + f*3) * 2 * Double.pi/154
                            let fold = sin(3*a+t) + 0.5*cos(7*a-2*f-t)
                            let r = radius*(0.25 + 0.72*f + 0.074*fold)
                            let px = x + cos(a)*r
                            let py = y + sin(a)*r*0.38 + (5 + 7*amplitude)*fold
                            let s = 1.0 + 0.7*cos(a*4+t)
                            path.addEllipse(in: CGRect(x: px, y: py, width: s, height: s))
                        }
                        let glint = 0.45 + 0.32*cos(f*13-phase*2)
                        context.fill(path, with: .color(tint.opacity(glint + 0.21*amplitude)))
                    }
                }.allowsHitTesting(false)
            }
            Text(site.tag).font(.headline).foregroundStyle(delta == nil ? .gray : tint)
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.87), in: Circle())
                .overlay(Circle().stroke(delta == nil ? .gray : tint, lineWidth: 1.5))
                .contentShape(Circle())
                .accessibilityLabel("地点 " + site.tag)
                .gesture(DragGesture().onChanged { value in
                    let initial = origin ?? site.point
                    origin = initial
                    site.point.x = min(0.95, max(0.05, initial.x + value.translation.width/geo.size.width))
                    site.point.y = min(0.79, max(0.21, initial.y + value.translation.height/geo.size.height))
                }.onEnded { _ in origin = nil })
                .position(x: x, y: y)
        }
    }
}

private struct SitePlot: View {
    let pair: SiteComparison
    let position: Double

    var body: some View {
        Canvas { context, size in
            let tracks: [(SiteComparison.Track,Color,[Double])] = [(pair.a,.mint,pair.marksA),(pair.b,.orange,pair.marksB)]
            var limit = 2.0
            for (track,_,_) in tracks {
                for i in track.values.indices {
                    limit = max(limit,ceil(abs(track.shift(at: i) ?? 0)))
                }
            }
            let step = (size.width-36)/Double(pair.count)
            func x(_ t: Double) -> Double { 36 + t*step }
            func y(_ db: Double) -> Double { size.height/2 - db/limit*(size.height/2 - 9) }
            let base = CGRect(x: x(Double(pair.reference.lowerBound)), y: 0, width: 10*step, height: size.height)
            context.fill(Path(base), with: .color(.white.opacity(0.08)))
            for value in [-limit,0,limit] {
                context.draw(Text(String(format:"%.0f",value)).font(.caption).foregroundStyle(.secondary),
                             at: CGPoint(x: 26, y: y(value)), anchor: .trailing)
                context.stroke(Path { p in
                    p.move(to: CGPoint(x: 36,y: y(value)))
                    p.addLine(to: CGPoint(x: size.width,y: y(value)))
                },with: .color(.white.opacity(0.13)))
            }
            func vertical(_ t: Double, _ color: Color, _ dashed: Bool) {
                let line = Path { p in
                    p.move(to: CGPoint(x: x(t), y: 0))
                    p.addLine(to: CGPoint(x: x(t), y: size.height))
                }
                context.stroke(line, with: .color(color),style: StrokeStyle(lineWidth: 1,dash: dashed ? [3,3] : []))
            }
            for (track,color,marks) in tracks {
                for mark in marks where (0...Double(pair.count)).contains(mark) {
                    vertical(mark,color.opacity(0.65),true)
                }
                var path = Path()
                var connected = false
                for i in track.values.indices {
                    guard let db = track.shift(at: i) else { connected = false; continue }
                    let start = CGPoint(x: x(Double(i)),y: y(db))
                    if connected { path.addLine(to: start) } else { path.move(to: start) }
                    path.addLine(to: CGPoint(x: start.x+step, y: start.y))
                    connected = true
                }
                context.stroke(path, with: .color(color), lineWidth: 1.7)
            }
            vertical(floor(position)+0.5,.white,false)
        }.accessibilityLabel("2 地点の基準からの差")
    }
}
