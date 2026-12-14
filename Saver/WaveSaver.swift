import ScreenSaver
import MetalKit

// No measurement, file access, or networking in the system-hosted view.
@objc(NamiNiwaSaverView)
final class WaveSaver: ScreenSaverView {
    private var garden: GardenView?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1.0 / (isPreview ? 15.0 : 30.0)
        let view = GardenView(frame: bounds, device: MTLCreateSystemDefaultDevice())
        guard view.failure == nil else { return nil }
        view.autoresizingMask = [.width, .height]
        view.scene = SceneSettings(trails: true, zen: true)
        view.isPaused = true // ScreenSaverView owns the frame timer.
        addSubview(view)
        garden = view
    }

    required init?(coder: NSCoder) { nil }
    override func animateOneFrame() { garden?.draw() }
}
