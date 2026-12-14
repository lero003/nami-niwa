import MetalKit

struct SceneSettings: Equatable {
    var yaw: Float = -0.22
    var pitch: Float = 0.29
    var signal: Float = 0.5
    var noise: Float? = 0.24
    var change: Float = 0
    var palette = 0
    var trails = false
    var zen = false
    var dim = false
    var still = false
    var reduced = false
    var lowPower = false
    var localized = false
    var segment = 0
    var sampleDate: Date?
    // World x, world depth, amplitude, age in seconds at the newest reading.
    var waves: [SIMD4<Float>] = []
    var variation: Float = 0
    var packets: Float = 0
    var faultAge: Float?

    var orbit: SIMD4<Float>?
    var connections: [SIMD4<Float>] = []

    // Keep the current layout and controls, but never flash in response to a new sample.
    var display: Self {
        guard reduced else { return self }
        var frame = self
        frame.still = true
        frame.sampleDate = nil
        frame.signal = 0.5
        frame.noise = nil
        frame.change = 0
        frame.variation = 0
        frame.packets = 0
        frame.faultAge = nil
        frame.waves = []
        if var weights = orbit {
            for i in 0..<3 where weights[i] > 0 { weights[i] = 0.85 }
            frame.orbit = weights
        }
        for i in frame.connections.indices {
            frame.connections[i].w = 1
            frame.connections[i].z = -1
        }
        return frame
    }
}

@MainActor
final class GardenView: MTKView {
    private var queue: MTLCommandQueue?
    private var pipeline: ParticleRenderer?
    private var elapsed: Float = 0
    private var lastFrame: CFTimeInterval?
    private var sampleElapsed: Float = 0
    private var light: Float = 0
    private var energy = SIMD3<Float>(0.5, 0.24, 0)
    private(set) var failure: String?
    var windowChanged: ((NSWindow?) -> Void)?
    private var hiddenByWindow = false
    private var displayedPoints: [SIMD4<Float>] = []
    var scene = SceneSettings() {
        didSet {
            guard oldValue != scene else { return }
            if oldValue.connections.isEmpty != scene.connections.isEmpty || oldValue.segment != scene.segment {
                energy = SIMD3(0.5, scene.noise ?? 0.24, 0)
                light = 0
            }
            if oldValue.sampleDate != scene.sampleDate { sampleElapsed = 0 }
            if oldValue.lowPower != scene.lowPower { preferredFramesPerSecond = scene.lowPower ? 15 : 30 }
            if oldValue.still != scene.still { updateTimer() }
            if scene.still && !hiddenByWindow { needsDisplay = true }
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let windowChanged else { return } // ScreenSaverView owns its timer.
        windowChanged(window)
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(visibilityChanged),
                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        visibilityChanged()
    }

    @objc private func visibilityChanged() {
        hiddenByWindow = window?.occlusionState.contains(.visible) != true
        updateTimer()
        if !hiddenByWindow { needsDisplay = true }
    }

    private func updateTimer() {
        lastFrame = nil
        isPaused = hiddenByWindow || scene.still
        enableSetNeedsDisplay = scene.still
    }

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        preferredFramesPerSecond = 30
        clearColor = MTLClearColorMake(0, 0, 0, 1)
        guard let device, let queue = device.makeCommandQueue() else {
            failure = "Metal を利用できません"
            return
        }
        self.queue = queue
        do {
            pipeline = try ParticleRenderer(device: device)
        } catch {
            failure = error.localizedDescription
        }
    }

    required init(coder: NSCoder) { fatalError("Use init(frame:device:)") }

    override func draw(_ dirtyRect: CGRect) {
        guard !hiddenByWindow, let pipeline, let buffer = queue?.makeCommandBuffer(),
              let pass = currentRenderPassDescriptor, let surface = currentDrawable else { return }
        let now = CACurrentMediaTime()
        let dt = Float(min(0.1, now - (lastFrame ?? now)))
        lastFrame = now
        if !scene.still {
            elapsed += dt
            sampleElapsed += dt
        }
        let target = SIMD3(scene.signal, scene.noise ?? 0.24, scene.change)
        let rate = SIMD3<Float>(scene.connections.isEmpty ? 3.2 : 2, 3.2, target.z > energy.z ? 10 : 5)
        energy += (target - energy) * (scene.still ? SIMD3(repeating: 1) : 1 - exp(-dt * rate))
        let fade: Float = !scene.connections.isEmpty && scene.variation < light ? 0.8 : 3
        light += (scene.variation - light) * (scene.still ? 1 : 1 - exp(-dt * fade))
        var frame = scene
        // Smooth anonymous rank slots without matching networks across snapshots.
        if !scene.still && !displayedPoints.isEmpty {
            let blend = 1 - exp(-dt * 4)
            for i in frame.connections.indices where i >= 2 {
                let old = i < displayedPoints.count ? displayedPoints[i] : SIMD4<Float>(0,0,-1,0)
                frame.connections[i].w = old.w + (frame.connections[i].w - old.w) * blend
                if old.z >= 0 && frame.connections[i].z >= 0 {
                    frame.connections[i].z = old.z + (frame.connections[i].z - old.z) * blend
                }
            }
        }
        displayedPoints = frame.connections
        pipeline.encode(buffer: buffer, pass: pass, width: Float(drawableSize.width),
                        scene: frame, elapsed: elapsed, energy: energy, sampleElapsed: sampleElapsed, light: light)
        buffer.present(surface)
        buffer.commit()
    }
}

struct ParticleRenderer {
    let pipeline: MTLRenderPipelineState

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source: gardenShader, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "garden")
        desc.fragmentFunction = library.makeFunction(name: "illuminate")
        let color = desc.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        color.destinationAlphaBlendFactor = .one
        pipeline = try device.makeRenderPipelineState(descriptor: desc)
    }

    func encode(buffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor, width: Float,
                scene: SceneSettings, elapsed: Float, energy: SIMD3<Float>, sampleElapsed: Float = 0, light: Float = 0) {
        let dark = scene.zen || scene.trails
        pass.colorAttachments[0].clearColor = dark ? MTLClearColorMake(0, 0, 0, 1)
            : MTLClearColorMake(0.018, 0.033, 0.063, 1)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let scale = min(3.0, max(0.7, width / 1550))
        let drift = scene.zen ? sin(elapsed * 0.095) * 0.55 : 0
        // Prepare each wavefront once per frame. Each vertex only evaluates the local displacement.
        var fronts: [SIMD4<Float>] = []
        if scene.localized {
            for wave in scene.waves.prefix(16) {
                let a = wave.z
                let phase = (wave.w + sampleElapsed) / (0.85 + 1.15 * a)
                guard phase < 1 else { continue }
                let radius = (0.11 + 0.78 * a) * (1 - pow(1 - phase, 1.45))
                let fade = min(1, phase * 10) * (1 - phase * phase)
                fronts.append(SIMD4(wave.x, wave.y, radius, a * fade))
            }
        }
        let count = fronts.count
        if fronts.isEmpty { fronts.append(.zero) }
        let age = (scene.faultAge ?? 2) + sampleElapsed
        let extras = scene.packets > 0 || age < 1 ? 2048 : 0
        let points = scene.connections
        let aspect = width / max(1, Float(pass.colorAttachments[0].texture?.height ?? 1))
        // Bound the combined particle count as more cache entries appear.
        let otherCount = max(0, points.count - 2)
        let perRecord = min(30_720, 139_200 / max(1, otherCount))
        var params = (
            SIMD4<Float>(Float(points.count),aspect,Float(perRecord),scene.noise == nil ? 0 : 1),
            SIMD4<Float>(elapsed, scale, 1.65, scene.trails ? 1 : 0),
            SIMD4<Float>(scene.yaw + drift, scene.pitch, energy.x, energy.y),
            SIMD4<Float>(scene.localized ? 0 : energy.z, Float(scene.palette), scene.dim ? 0.13 : 1, scene.zen ? 1 : 0),
            scene.orbit ?? SIMD4<Float>(0, 0, 0, -1),
            SIMD4<Float>(Float(count), light, scene.packets, age)
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
        fronts.withUnsafeBytes { data in
            encoder.setVertexBytes(data.baseAddress!, length: data.count, index: 1)
        }
        (points.isEmpty ? [SIMD4<Float>.zero] : points).withUnsafeBytes { data in
            encoder.setVertexBytes(data.baseAddress!, length: data.count, index: 2)
        }
        let vertices = points.count >= 2
            ? points.count * 2304 + 46080 + otherCount * perRecord + 4800
            : 178200 + (scene.orbit == nil ? count * 1024 : 0) + extras
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: vertices)
        encoder.endEncoding()
    }
}
