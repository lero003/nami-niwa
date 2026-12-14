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
    @State private var zen = false
    @State private var enteredFullScreen = false
    @State private var yaw: Float = -0.22
    @State private var pitch: Float = 0.29
    @State private var origin: SIMD2<Float>?
    @State private var failure: String?
    @AppStorage("adaptiveLight") private var adaptiveLight = true
    @AppStorage("trails") private var trails = false
    @AppStorage("localizedWaves") private var localized = true
    @AppStorage("sensitivity") private var sensitivity = Sensitivity.high
    @AppStorage("palette") private var palette = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var settings: SceneSettings {
        let sample = monitor.current
        let reading = sample?.reading
        let signal = Float((reading?.signal ?? -65) + 90) / 60
        let noise = Float((reading?.noise ?? -100) + 100) / 30
        return SceneSettings(yaw: yaw, pitch: pitch, signal: min(1, max(0, signal)),
            noise: min(1, max(0, noise)), change: Float(sample?.response(sensitivity) ?? 0),
            palette: palette, trails: trails, zen: zen, dim: reading == nil,
            still: monitor.paused || reduceMotion,
            localized: localized,
            sampleDate: sample?.date,
            waves: localized ? monitor.history.ripples(sensitivity).map(\.vector) : [],
            variation: adaptiveLight ? (monitor.variation?.glow ?? 0) : 0)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                let scene = settings
                ZStack {
                    MetalSurface(scene: scene, failure: $failure)
                    if !zen && !trails && monitor.current != nil {
                        Endpoint(router: true, color: gardenColors(palette).0)
                            .position(scene.anchor(-1, in: geo.size))
                        Endpoint(router: false, color: gardenColors(palette).1)
                            .position(scene.anchor(1, in: geo.size))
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
                .onTapGesture(count: 2) { toggleZen() }
            }
            .ignoresSafeArea()

            if !zen {
                VStack(spacing: 0) {
                    Header(monitor: monitor, palette: $palette, trails: $trails, sensitivity: $sensitivity,
                           localized: $localized, reset: reset, zen: toggleZen)
                    if case .running(_, let elapsed) = monitor.trial {
                        TrialPrompt(elapsed: elapsed)
                    }
                    Spacer()
                    Dashboard(monitor: monitor)
                }
            } else {
                Button("観賞を終了", action: toggleZen)
                    .keyboardShortcut("f", modifiers: .command)
                    .opacity(0)
            }
        }
        .foregroundStyle(.white)
        .onExitCommand { if zen { toggleZen() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            zen = false
            enteredFullScreen = false
        }
        .task(id: RunKey(input: monitor.input, paused: monitor.paused)) { await monitor.run() }
    }

    private struct RunKey: Equatable {
        let input: Input
        let paused: Bool
    }

    private func reset() {
        yaw = -0.22
        pitch = 0.29
    }

    private func toggleZen() {
        let window = NSApp.keyWindow
        zen.toggle()
        if zen {
            enteredFullScreen = window?.styleMask.contains(.fullScreen) == false
            if enteredFullScreen { window?.toggleFullScreen(nil) }
            NSCursor.setHiddenUntilMouseMoves(true)
        } else if enteredFullScreen {
            enteredFullScreen = false
            if window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) }
        }
    }
}

private struct MetalSurface: NSViewRepresentable {
    let scene: SceneSettings
    @Binding var failure: String?

    func makeNSView(context: Context) -> GardenView {
        let view = GardenView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        if let error = view.failure {
            Task { @MainActor in failure = error }
        }
        return view
    }

    func updateNSView(_ view: GardenView, context: Context) {
        view.scene = scene
    }
}

private struct Endpoint: View {
    let router: Bool
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [color.opacity(0.45), .clear],
                                        center: .center, startRadius: 0, endRadius: 52))
            ForEach([28, 45, 68], id: \.self) { width in
                Ellipse().stroke(color.opacity(12 / Double(width)), lineWidth: 0.8)
                    .frame(width: CGFloat(width), height: CGFloat(width) * 0.33)
            }
            Circle().fill(.white).frame(width: 7, height: 7).shadow(color: color, radius: 5)
            Rectangle().fill(LinearGradient(colors: [color.opacity(0.34), color], startPoint: .top, endPoint: .bottom))
                .frame(width: 1, height: 53).offset(y: -34)
            Label(router ? "ルーター" : "この Mac", systemImage: router ? "wifi" : "desktopcomputer")
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.56), in: Capsule())
                .overlay(Capsule().stroke(color.opacity(0.42), lineWidth: 0.7))
                .offset(y: -75)
        }
        .frame(width: 112, height: 112)
        .allowsHitTesting(false)
    }
}

func gardenColors(_ index: Int) -> (Color, Color) {
    switch index {
    case 1: (.blue, .mint)
    case 2: (.purple, .yellow)
    default: (.mint, .orange)
    }
}
