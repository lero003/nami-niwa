// Optional deterministic preview. Renders with the same Metal pipeline as both binaries.
import MetalKit

@main
enum Preview {
    static func main() throws {
        let width = 1440, height = 810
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
        var h = History(cadence: .live)
        // Isolated signal gain, noise drop, then two overlapping larger steps.
        let changes = [(0.0,-60,-95), (0.3,-59,-95), (1.9,-59,-97),
                       (3.6,-63,-97), (4.1,-63,-94), (5.9,-61,-96)]
        for frame in 0..<480 {
            try autoreleasepool {
                let time = Float(frame % 240) / 30
                let trails = frame >= 240
                if frame % 240 == 0 { h = History(cadence: .live) }
                while h.samples.count < changes.count && changes[h.samples.count].0 <= Double(time) {
                    let (start, signal, noise) = changes[h.samples.count]
                    h.append(Reading(signal: signal, noise: noise, channel: "demo")!,
                             at: origin.addingTimeInterval(start))
                }
                let energy = SIMD3<Float>(0.5, 0.25, 0)
                let waves = h.ripples(.high).map(\.vector)
                let age = time - Float(h.samples.last!.date.timeIntervalSince(origin))
                let buffer = queue.makeCommandBuffer()!
                renderer.encode(buffer: buffer, pass: pass, width: Float(width),
                                scene: SceneSettings(trails: trails, zen: true, localized: true, waves: waves),
                                elapsed: time + (trails ? 3 : 0), energy: energy, sampleElapsed: age)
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
