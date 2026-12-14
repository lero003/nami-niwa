import SwiftUI
import GardenCore

struct ConnectionLabels: View {
    let points: [Connections.Point]
    let demo: Bool

    private func caption(_ source: Connections.Source) -> String {
        switch source {
        case .mac: "Mac"
        case .router(let band): (demo ? "合成" : "接続中") + (band.map { "  ·  " + $0.label } ?? "")
        case .nearby: ""
        }
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(points.prefix(2)) { point in
                let x = (1 + CGFloat(point.position.x)) * geo.size.width/2
                let y = (1 - CGFloat(point.position.y)) * geo.size.height/2
                Text(caption(point.id))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(point.id == .mac ? Color.white : .mint)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.42), in: Capsule())
                    .fixedSize()
                    .position(x: max(80, min(geo.size.width-80,x)),
                              y: y + (point.position.y > 0.25 ? -34 : 34))
            }
        }.allowsHitTesting(false)
    }
}
