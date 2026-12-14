import AppKit
import Testing
@testable import NamiNiwa

@Test @MainActor func pausedMarkDoesNotAttachToStaleSample() {
    let monitor = Monitor()
    monitor.record(.demo(1))
    monitor.paused = true
    monitor.mark()
    monitor.paused = false
    monitor.mark()
    #expect(monitor.current?.marked == false)
    monitor.record(.demo(2))
    monitor.mark()
    #expect(monitor.current?.marked == true)
}

@Test @MainActor func lostClientFinishesOnlyItsOwnSubscription() async {
    for invalidated in [true, false] {
        let events = LinkEvents(interface: "test")
        events.linkDidChangeForWiFiInterface(withName: "other")
        if invalidated { events.clientConnectionInvalidated() }
        else { events.clientConnectionInterrupted() }
        events.linkDidChangeForWiFiInterface(withName: "test")
        var iterator = events.changes.stream.makeAsyncIterator()
        let ended = await iterator.next() == nil
        #expect(ended)
    }
}

@MainActor private final class TestWindow: NSWindow {
    var requests = 0
    var full = false
    override var isKeyWindow: Bool { true }
    override var styleMask: NSWindow.StyleMask {
        get { full ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }
    override func toggleFullScreen(_ sender: Any?) { requests += 1 }
}

@Test @MainActor func viewingModeWaitsForTheRightWindowAndIgnoresRepeatedToggles() {
    _ = NSApplication.shared
    let host = TestWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    let other = TestWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    let mode = ViewingMode()
    mode.attach(host)
    mode.toggle()
    mode.toggle()
    #expect(!mode.active && host.requests == 1)
    host.full = true
    NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: other)
    #expect(!mode.active)
    NotificationCenter.default.post(name: NSWindow.didEnterFullScreenNotification, object: host)
    #expect(mode.active)
    mode.toggle()
    mode.toggle()
    #expect(!mode.active && host.requests == 2)
    mode.attach(other)
    mode.toggle()
    #expect(other.requests == 1)
    mode.attach(nil)
}
