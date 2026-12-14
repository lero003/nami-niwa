import ScreenSaver
import MetalKit

let app = NSApplication.shared
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let bundle = Bundle(url: url)!
let saverClass = bundle.principalClass as! ScreenSaverView.Type
for preview in [true, false, true, false] {
    weak var releasedView: ScreenSaverView?
    autoreleasepool {
        let frame = NSRect(x: 0, y: 0, width: preview ? 320 : 1280, height: preview ? 180 : 720)
        let view = saverClass.init(frame: frame, isPreview: preview)!
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        guard let metal = view.subviews.first as? MTKView, metal.device != nil, metal.isPaused else {
            fatalError("Missing Metal view or duplicate timer")
        }
        view.startAnimation()
        view.animateOneFrame()
        view.stopAnimation()
        print("Loaded saver, preview=\(preview), size=\(view.bounds.size)")
        releasedView = view
        window.contentView = nil
    }
    precondition(releasedView == nil, "Saver retained after closing the host")
}
