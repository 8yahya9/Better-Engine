import Foundation
import AppKit

/// Forwards global mouse movement and click events (normalized to each display) to interactive
/// desktop Scene and Web wallpapers while keeping the desktop window click-through for Finder icons.
final class GlobalMouseMonitor {
    static let shared = GlobalMouseMonitor()

    struct MousePayload {
        let screenID: String
        let normX: Double // 0...1 left-to-right
        let normY: Double // 0...1 top-to-bottom (browser/canvas coordinate system)
        let isDown: Bool
        let isClick: Bool
    }

    private var globalMoveMonitor: Any?
    private var globalClickMonitor: Any?
    private var localMoveMonitor: Any?
    private var lastEmitTime: CFAbsoluteTime = 0
    private var isMouseDown: Bool = false

    var onMouseEvent: ((MousePayload) -> Void)?

    private init() {}

    func start() {
        stop()

        globalMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            self?.handleMouse(isClick: false, isDown: event.type == .leftMouseDragged)
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            let down = event.type == .leftMouseDown
            self?.isMouseDown = down
            self?.handleMouse(isClick: down, isDown: down)
        }

        localMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.handleMouse(isClick: false, isDown: false)
            return event
        }
    }

    func stop() {
        if let m = globalMoveMonitor { NSEvent.removeMonitor(m) }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m) }
        if let m = localMoveMonitor { NSEvent.removeMonitor(m) }
        globalMoveMonitor = nil
        globalClickMonitor = nil
        localMoveMonitor = nil
    }

    private func handleMouse(isClick: Bool, isDown: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        // Throttle move events to ~60Hz, always emit clicks immediately
        if !isClick && (now - lastEmitTime) < (1.0 / 60.0) {
            return
        }
        lastEmitTime = now

        let loc = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            if NSMouseInRect(loc, screen.frame, false) {
                let normX = (loc.x - screen.frame.minX) / max(1.0, screen.frame.width)
                let normY = 1.0 - ((loc.y - screen.frame.minY) / max(1.0, screen.frame.height))
                let payload = MousePayload(
                    screenID: screen.auraDisplayID,
                    normX: min(1.0, max(0.0, normX)),
                    normY: min(1.0, max(0.0, normY)),
                    isDown: isDown || isMouseDown,
                    isClick: isClick
                )
                onMouseEvent?(payload)
                break
            }
        }
    }
}

extension NSScreen {
    var auraDisplayID: String {
        if let num = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "\(num.uint32Value)"
        }
        return localizedName
    }

    var auraDisplayLabel: String {
        let w = Int(frame.width)
        let h = Int(frame.height)
        return "\(localizedName) (\(w)×\(h))"
    }
}
