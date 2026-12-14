import Foundation

/// A projection of anonymous readings. A slot is a rank in one snapshot, never a device ID.
public struct Connections: Sendable {
    public enum Source: Hashable, Sendable {
        case mac
        case router(RadioBand?)
        case nearby(Int)
    }

    public struct Point: Identifiable, Sendable {
        public let id: Source
        public let position: SIMD2<Float>
        public let brightness: Float
        public let noise: Int?

        // Slot 0 is the Mac, 1 is the current link. Negative noise weight means missing.
        public var vector: SIMD4<Float> {
            let weight = noise.map { min(1, max(0, Float($0 + 100) / 30)) } ?? -1
            return SIMD4(position.x, position.y, weight, brightness)
        }
    }

    public let points: [Point]

    public init(reading: Reading?, cache: BandCache?, expanded: Bool,
                yaw: Float = -0.22, pitch: Float = 0.29, compact: Bool = false, centered: Bool = false) {
        guard let reading else { points = []; return }
        let records = expanded ? cache?.lights ?? [] : []
        let solo = records.isEmpty
        let rotation = yaw + 0.22
        let tilt = pitch - 0.29
        func point(_ id: Source, _ angle: Float, _ radius: Float, _ value: Float, noise: Int? = nil) -> Point {
            let theta = angle + rotation
            let depth = sin(theta) * sin(tilt)
            let scale = radius / (1 - 0.13 * depth)
            let center: Float = centered ? 0 : (compact ? 0.26 : 0.02)
            let height: Float = compact ? 0.41 : (centered ? 0.89 : 0.77)
            let pos = SIMD2<Float>(scale*cos(theta), center + height*scale*sin(theta)*cos(tilt))
            return Point(id: id, position: pos, brightness: value, noise: noise)
        }

        let angle: Float = 0.15
        var nodes = [point(.mac, .pi + angle, solo ? 0.68 : 0, 1),
                     point(.router(reading.band), angle, solo ? 0.68 : 0.8,
                           BandField.light(reading.signal), noise: reading.noise)]
        // Leave a clear opening for the live wave. Fixed slots avoid jumping when the count changes.
        for (index, record) in records.enumerated() {
            let turn = (0.5 + 0.618034 * Float(index)).truncatingRemainder(dividingBy: 1)
            let a = angle + 0.49 + (2 * Float.pi - 0.98) * turn
            let radius = 0.55 + 0.31 * (0.5 + 0.5 * cos(Float(index) * 1.71))
            nodes.append(point(.nearby(index), a, radius, BandField.light(record.signal), noise: record.noise))
        }
        points = nodes
    }
}
