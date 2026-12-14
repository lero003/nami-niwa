import ScreenSaver
import MetalKit

// No measurement, file access, or networking in the system-hosted view.
@objc(NamiNiwaSaverView)
final class WaveSaver: ScreenSaverView {
    private let notifications = NSWorkspace.shared.notificationCenter
    private var garden: GardenView?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        let view = GardenView(frame: bounds, device: MTLCreateSystemDefaultDevice())
        guard view.failure == nil else { return nil }
        view.autoresizingMask = [.width, .height]
        view.isPaused = true // ScreenSaverView owns the frame timer.
        addSubview(view)
        garden = view
        notifications.addObserver(self, selector: #selector(updateMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        updateMotion()
    }

    required init?(coder: NSCoder) { nil }

    deinit { notifications.removeObserver(self) }

    @objc private func updateMotion() {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        animationTimeInterval = reduced ? 1 : 1.0 / (isPreview ? 15.0 : 30.0)
        garden?.scene = SceneSettings(trails: true, zen: true, reduced: reduced).display
        garden?.isPaused = true
        garden?.needsDisplay = true
    }

    override func animateOneFrame() {
        guard garden?.scene.reduced != true else { return }
        garden?.draw()
    }
}
