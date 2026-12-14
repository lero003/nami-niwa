import AppKit
import Observation

/// Observe only the window that owns the Metal surface. Never use a sheet as a target.
@MainActor @Observable
final class ViewingMode: NSObject {
    private(set) var active = false
    @ObservationIgnored private weak var window: NSWindow?
    private var enteredHere = false
    @ObservationIgnored private var transition: Task<Void, Never>?

    deinit {
        transition?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    func attach(_ target: NSWindow?) {
        guard window !== target else { return }
        let center = NotificationCenter.default
        center.removeObserver(self)
        transition?.cancel()
        transition = nil
        enteredHere = false
        active = false
        window = target
        guard let target else { return }
        for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(startTransition), name: name, object: target)
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.addObserver(self, selector: #selector(finishTransition), name: name, object: target)
        }
    }

    func toggle() {
        guard let window, window.attachedSheet == nil, window.isKeyWindow, transition == nil else { return }
        if active {
            active = false
            if enteredHere && window.styleMask.contains(.fullScreen) {
                startTransition()
                window.toggleFullScreen(nil)
            }
            enteredHere = false
        } else {
            enteredHere = !window.styleMask.contains(.fullScreen)
            if enteredHere {
                startTransition()
                window.toggleFullScreen(nil)
            } else {
                active = true
                NSCursor.setHiddenUntilMouseMoves(true)
            }
        }
    }

    @objc private func startTransition() {
        transition?.cancel()
        // AppKit can reject a transition without posting a completion notification.
        transition = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.finishTransition()
        }
    }

    @objc private func finishTransition() {
        transition?.cancel()
        transition = nil
        if window?.styleMask.contains(.fullScreen) != true {
            enteredHere = false
            active = false
        } else if enteredHere {
            active = true
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }
}
