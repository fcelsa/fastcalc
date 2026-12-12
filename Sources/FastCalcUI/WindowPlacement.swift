//
// Provides screen-aware initial and repositioned window frames.
//

import AppKit

public enum WindowPlacement {
    public static let minimumSize = NSSize(width: 432, height: 280)
    public static let margin: CGFloat = 16

    public static func bottomRightFrame(on screen: NSScreen, size: NSSize = minimumSize) -> NSRect {
        let visible = screen.visibleFrame
        let originX = visible.maxX - size.width - margin
        let originY = visible.minY + margin
        return NSRect(origin: NSPoint(x: originX, y: originY), size: size)
    }

    public static func bottomLeftFrame(on screen: NSScreen, size: NSSize = minimumSize) -> NSRect {
        let visible = screen.visibleFrame
        let originX = visible.minX + margin
        let originY = visible.minY + margin
        return NSRect(origin: NSPoint(x: originX, y: originY), size: size)
    }

    public static func bottomFrame(on screen: NSScreen, corner: DefaultWindowCorner, size: NSSize = minimumSize) -> NSRect {
        switch corner {
        case .bottomLeft:
            return bottomLeftFrame(on: screen, size: size)
        case .bottomRight:
            return bottomRightFrame(on: screen, size: size)
        }
    }

    public static func screenContainingMouse() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
    }

    public static func centeredFrame(on screen: NSScreen, size: NSSize) -> NSRect {
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2
        )
        return NSRect(origin: origin, size: size)
    }
}
