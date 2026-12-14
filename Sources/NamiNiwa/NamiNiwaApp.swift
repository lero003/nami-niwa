import SwiftUI
import MetalKit
import GardenCore

@main
struct NamiNiwaApp: App {
    var body: some Scene {
        Window("波庭", id: "garden") {
            GardenScreen()
                .preferredColorScheme(.dark)
                .frame(minWidth: 800, minHeight: 540)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1150, height: 730)
        .windowResizability(.contentMinSize)
    }
}

struct GardenScreen: View {
    @State private var monitor = Monitor()
    @State private var sites = SiteSession()
    @State private var viewing = ViewingMode()
    private var zen: Bool { viewing.active }
    private var useCache: Bool { includeCachedBands && (style == .links || style == .orbit) }
    @AppStorage("lowPower") private var lowPower = false
    @State private var showData = false
    @State private var yaw: Float = -0.22
    @State private var pitch: Float = 0.29
    @State private var origin: SIMD2<Float>?
    @State private var failure: String?
    @AppStorage("adaptiveLight") private var adaptiveLight = true
    @AppStorage("packetLight") private var packetLight = false
    @AppStorage("errorLight") private var errorLight = false
    @AppStorage("gardenStyle") private var style = ParticleStyle.links
    @AppStorage("includeCachedBands") private var includeCachedBands = true
    @AppStorage("localizedWaves") private var localized = true
    @AppStorage("sensitivity") private var sensitivity = Sensitivity.high
    @AppStorage("palette") private var palette = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var connections: [Connections.Point] {
        guard style == .links else { return [] }
        let cache = monitor.input == .demo ? BandCache.example : monitor.cache
        return Connections(reading: monitor.current?.reading, cache: cache,
                           expanded: includeCachedBands, yaw: yaw, pitch: pitch,
                           compact: showData && !zen, centered: zen).points
    }

    private func settings(_ points: [Connections.Point]) -> SceneSettings {
        let sample = monitor.current
        let reading = sample?.reading
        let signal = style == .links ? monitor.history.linkWidth(sensitivity) : Float((reading?.signal ?? -65) + 90) / 60
        let showTraffic = style != .links && (monitor.measureTraffic || monitor.input == .demo)
        let waves = localized && !reduceMotion ? monitor.history.ripples(sensitivity, noiseOnly: style == .links) : []
        let response: Float
        if localized || reduceMotion { response = 0 }
        else if style == .links { response = monitor.history.noiseResponse(sensitivity) }
        else { response = Float(sample?.response(sensitivity) ?? 0) }
        let light = monitor.history.networkLight(packets: showTraffic && packetLight,
                                                 errors: showTraffic && errorLight, reduceMotion: reduceMotion)
        let glow = style == .links ? monitor.variation?.linkGlow : monitor.variation?.glow
        return SceneSettings(yaw: yaw, pitch: pitch, signal: min(1, max(0, signal)),
            noise: reading?.noiseWeight, change: response,
            palette: palette, trails: style == .trails, zen: zen, dim: reading == nil,
            still: monitor.paused, reduced: reduceMotion, lowPower: lowPower,
            localized: localized,
            segment: monitor.segment, sampleDate: sample?.date,
            waves: waves.map(\.vector),
            variation: !reduceMotion && adaptiveLight ? (glow ?? 0) : 0,
            packets: light.packets, faultAge: light.faultAge,
            orbit: style == .orbit ? (includeCachedBands ? monitor.field : BandField(reading)).vector
                : (style == .links ? .zero : nil),
            connections: points.map(\.vector))
    }

    var body: some View {
        let points = connections
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                let scene = settings(points)
                ZStack {
                    MetalSurface(scene: scene, viewing: viewing, failure: $failure)
                    if !zen && !points.isEmpty {
                        ConnectionLabels(points: points, demo: monitor.input == .demo)
                    }
                    if let failure {
                        Text(failure).padding().background(.black.opacity(0.8))
                    } else if let reason = monitor.message {
                        VStack(spacing: 14) {
                            Image(systemName: "wifi.slash").font(.title)
                            Text(reason)
                            if !zen {
                                Button("デモを見る") { monitor.select(.demo) }
                            }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture().onChanged { value in
                    let start = origin ?? SIMD2(yaw, pitch)
                    origin = start
                    yaw = start.x + Float(value.translation.width / geo.size.width) * 4
                    pitch = min(0.95, max(-0.75, start.y - Float(value.translation.height / geo.size.height) * 2.4))
                }.onEnded { _ in origin = nil })
                .onTapGesture(count: 2) { viewing.toggle() }
            }
            .ignoresSafeArea()

            if !zen {
                VStack(spacing: 0) {
                    Header(monitor: monitor, palette: $palette, style: $style, sensitivity: $sensitivity,
                           localized: $localized, reset: reset, zen: viewing.toggle)
                    if case .running(_, let elapsed) = monitor.trial {
                        TrialPrompt(elapsed: elapsed, order: monitor.order)
                    }
                    Spacer()
                    if style == .orbit, monitor.current != nil {
                        BandLegend(field: includeCachedBands ? monitor.field : BandField(monitor.current?.reading))
                    }
                    GardenControls(monitor: monitor, sites: sites,
                                   nearbyCount: style == .links && includeCachedBands ? max(0, points.count - 2) : nil,
                                   showData: $showData)
                    if showData { Dashboard(monitor: monitor) }
                }
            } else {
                VStack {
                    if case .running(_, let elapsed) = monitor.trial {
                        TrialPrompt(elapsed: elapsed, order: monitor.order)
                    }
                    if monitor.paused { Label("一時停止中", systemImage: "pause.fill") }
                    Spacer()
                }.padding(.top, 24).allowsHitTesting(false)
                Group {
                    Button("観賞を終了", action: viewing.toggle)
                        .keyboardShortcut("f", modifiers: .command)
                    Button(monitor.paused ? "再開" : "一時停止") { monitor.paused.toggle() }
                        .keyboardShortcut(.space, modifiers: [])
                }.opacity(0).allowsHitTesting(false)
            }
        }
        .foregroundStyle(.white)
        .onExitCommand { if zen { viewing.toggle() } }
        .task { await monitor.watchConnection() }
        .task(id: CacheKey(segment: monitor.segment, channel: monitor.current?.reading.channel,
                           input: monitor.input, enabled: useCache, paused: monitor.paused)) {
            await monitor.refreshCache(enabled: useCache)
        }
        .task(id: RunKey(input: monitor.input, paused: monitor.paused, cadence: monitor.cadence)) { await monitor.run() }
    }

    private struct CacheKey: Equatable {
        let segment: Int
        let channel: String?
        let input: Input
        let enabled, paused: Bool
    }

    private struct RunKey: Equatable {
        let input: Input
        let paused: Bool
        let cadence: History.Cadence
    }

    private func reset() {
        yaw = -0.22
        pitch = 0.29
    }
}

private struct MetalSurface: NSViewRepresentable {
    let scene: SceneSettings
    let viewing: ViewingMode
    @Binding var failure: String?

    func makeNSView(context: Context) -> GardenView {
        let view = GardenView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.windowChanged = viewing.attach
        if let error = view.failure {
            Task { @MainActor in failure = error }
        }
        return view
    }

    func updateNSView(_ view: GardenView, context: Context) {
        view.scene = scene.display
    }
}
