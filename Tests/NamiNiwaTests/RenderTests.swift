import MetalKit
import Testing
@testable import NamiNiwa

@Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
@MainActor func hiddenWindowPausesTheRendererEvenAfterChangingOptions() throws {
    _ = NSApplication.shared
    let frame = NSRect(x: 0, y: 0, width: 320, height: 180)
    let host = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    let view = GardenView(frame: frame, device: MTLCreateSystemDefaultDevice())
    try #require(view.failure == nil)
    view.windowChanged = { _ in }
    host.contentView = view
    #expect(view.isPaused)
    view.scene = SceneSettings(reduced: true, lowPower: true).display
    #expect(view.isPaused && view.preferredFramesPerSecond == 15)
    view.scene = SceneSettings()
    #expect(view.isPaused && view.preferredFramesPerSecond == 30)
    host.contentView = nil
}
