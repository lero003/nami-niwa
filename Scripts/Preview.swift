// Optional deterministic preview. Renders with the same Metal pipeline as both binaries.
import MetalKit

@main
enum Preview {
    static func main() throws {
        let width = 1440, height = 810
        let network = CommandLine.arguments.contains("--network")
        let orbit = CommandLine.arguments.contains("--orbit")
        let links = CommandLine.arguments.contains("--links")
        let device = MTLCreateSystemDefaultDevice()!
        let renderer = try ParticleRenderer(device: device)
        let queue = device.makeCommandQueue()!
        let spec = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                            height: height, mipmapped: false)
        spec.storageMode = .shared
        spec.usage = .renderTarget
        let target = device.makeTexture(descriptor: spec)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        var bytes = Data(count: width * height * 4)
        let origin = Date(timeIntervalSince1970: 0)
        var h = History(cadence: .slow)
        // Isolated signal gain, noise drop, then two overlapping larger steps.
        let changes = [(0.0,-60,-95), (0.3,-59,-95), (1.9,-59,-97),
                       (3.6,-63,-97), (4.1,-63,-94), (5.9,-61,-96)]
        var widthSignal: Float = 0.5
        var halo: Float = 0
        var tick = -88
        for frame in 0..<480 {
            try autoreleasepool {
                let time = Float(frame % 240) / 30
                let trails = frame >= 240
                if frame % 240 == 0 { h = History(cadence: .slow) }
                if links && frame % 240 == 0 {
                    h = History(cadence: .live)
                    tick = -88
                    widthSignal = 0.5
                    halo = 0
                }
                while links && Float(tick) / 4 <= time {
                    let t = Double(tick) / 4
                    let step = changes.last { $0.0 <= t } ?? changes[0]
                    let sway = (2.5..<4.5).contains(t) && tick.isMultiple(of: 2) ? 2 : 0
                    h.append(Reading(signal: step.1 + sway, noise: step.2, channel: "5 GHz", band: .five)!,
                             at: origin.addingTimeInterval(t))
                    tick += 1
                }
                while !links && h.samples.count < changes.count && changes[h.samples.count].0 <= Double(time) {
                    let (start, signal, noise) = changes[h.samples.count]
                    h.append(Reading(signal: signal, noise: noise, channel: "demo")!,
                             at: origin.addingTimeInterval(start))
                }
                var energy = SIMD3<Float>(0.5, 0.25, 0)
                let waves = h.ripples(.high, noiseOnly: links).map(\.vector)
                let age = time - Float(h.samples.last!.date.timeIntervalSince(origin))
                let buffer = queue.makeCommandBuffer()!
                var scene = SceneSettings(trails: trails, zen: true, localized: true, waves: waves)
                if orbit {
                    scene.trails = false
                    scene.orbit = SIMD4(0.73, 0.95, 0.72, 2)
                }
                if links {
                    let reading = h.samples.last!.reading
                    widthSignal += (h.linkWidth(.high) - widthSignal) * (1 - exp(-2.0 / 30))
                    let glow = h.variation?.linkGlow ?? 0
                    halo += (glow - halo) * (1 - exp(-(glow < halo ? 0.8 : 3) / 30))
                    energy = SIMD3(widthSignal, reading.noiseWeight ?? 0.24, 0)
                    scene.noise = reading.noiseWeight
                    scene.trails = false
                    scene.connections = Connections(reading: reading, cache: .example,
                                                    expanded: trails, centered: true).points.map(\.vector)
                }
                if network {
                    // Fixed synthetic packet bursts and two fault events per scene.
                    scene.packets = 0.55 + 0.4 * sin(3 * time)
                    if time >= 5.9 { scene.faultAge = time - 5.9 - age }
                    else if time >= 1.9 { scene.faultAge = time - 1.9 - age }
                }
                renderer.encode(buffer: buffer, pass: pass, width: Float(width), scene: scene,
                                elapsed: (orbit || links) ? Float(frame) / 30 : time + (trails ? 3 : 0), energy: energy, sampleElapsed: age, light: halo)
                buffer.commit()
                buffer.waitUntilCompleted()
                if let error = buffer.error { throw error }
                bytes.withUnsafeMutableBytes {
                    target.getBytes($0.baseAddress!, bytesPerRow: width*4,
                                    from: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0)
                }
                try FileHandle.standardOutput.write(contentsOf: bytes)
            }
        }
    }
}
