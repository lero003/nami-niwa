import MetalKit

struct SceneSettings: Equatable {
    var yaw: Float = -0.22
    var pitch: Float = 0.29
    var signal: Float = 0.5
    var noise: Float = 0.24
    var change: Float = 0
    var palette = 0
    var trails = false
    var zen = false
    var dim = false
    var still = false
    var localized = false
    var sampleDate: Date?
    // World x, world depth, amplitude, age in seconds at the newest reading.
    var waves: [SIMD4<Float>] = []
    var variation: Float = 0

    func anchor(_ side: Float, in size: CGSize) -> CGPoint {
        let x = 0.595 * side
        let z = -x * sin(yaw)
        let scale = 0.5 / (1 - z * 0.32)
        return CGPoint(x: size.width * CGFloat(0.5 + x * cos(yaw) * scale),
                       y: size.height * CGFloat(0.5 + z * sin(pitch) * 1.65 * scale))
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
    var scene = SceneSettings() {
        didSet {
            if oldValue.sampleDate != scene.sampleDate {
                sampleElapsed = scene.still ? 0.18 : 0
            }
            if oldValue.still != scene.still {
                lastFrame = nil
                isPaused = scene.still
            }
            if scene.still && oldValue != scene { draw() }
        }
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
        guard let pipeline, let buffer = queue?.makeCommandBuffer(),
              let pass = currentRenderPassDescriptor, let surface = currentDrawable else { return }
        let now = CACurrentMediaTime()
        let dt = Float(min(0.1, now - (lastFrame ?? now)))
        lastFrame = now
        if !scene.still {
            elapsed += dt
            sampleElapsed += dt
        }
        let target = SIMD3(scene.signal, scene.noise, scene.change)
        let rate = SIMD3<Float>(3.2, 3.2, target.z > energy.z ? 10 : 5)
        energy += (target - energy) * (scene.still ? SIMD3(repeating: 1) : 1 - exp(-dt * rate))
        light += (scene.variation - light) * (scene.still ? 1 : 1 - exp(-dt * 3))
        pipeline.encode(buffer: buffer, pass: pass, width: Float(drawableSize.width),
                        scene: scene, elapsed: elapsed, energy: energy, sampleElapsed: sampleElapsed, light: light)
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
        var params = (
            SIMD4<Float>(elapsed, scale, 1.65, scene.trails ? 1 : 0),
            SIMD4<Float>(scene.yaw + drift, scene.pitch, energy.x, energy.y),
            SIMD4<Float>(scene.localized ? 0 : energy.z, Float(scene.palette), scene.dim ? 0.13 : 1, scene.zen ? 1 : 0),
            SIMD4<Float>(Float(count), light, 0, 0)
        )
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
        fronts.withUnsafeBytes { data in
            encoder.setVertexBytes(data.baseAddress!, length: data.count, index: 1)
        }
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 178200 + count * 1024)
        encoder.endEncoding()
    }
}
