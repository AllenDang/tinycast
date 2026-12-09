import CoreGraphics
import Foundation

struct AuxWindowPlacement: Codable {
    struct Display {
        let id: String?
        let visibleFrame: CGRect
    }

    let displayID: String?
    let offset: CGPoint
    let size: CGSize

    init?(frame: CGRect, on display: Display) {
        guard Self.isValid(frame), Self.isValid(display.visibleFrame) else { return nil }
        displayID = display.id
        offset = CGPoint(x: frame.minX - display.visibleFrame.minX, y: display.visibleFrame.maxY - frame.maxY)
        size = frame.size
    }

    func restoredFrame(on displays: [Display]) -> CGRect? {
        let savedDisplay = displayID.flatMap { id in displays.first { $0.id == id } }
        guard let visible = (savedDisplay ?? displays.first)?.visibleFrame else { return nil }
        let origin = if savedDisplay != nil {
            CGPoint(x: visible.minX + offset.x, y: visible.maxY - offset.y - size.height)
        } else {
            CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        }
        return Self.fitting(CGRect(origin: origin, size: size), in: visible)
    }

    static func fitting(_ frame: CGRect, in visible: CGRect) -> CGRect? {
        guard isValid(frame), isValid(visible) else { return nil }
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        return CGRect(
            x: min(max(frame.minX, visible.minX), visible.maxX - width),
            y: min(max(frame.minY, visible.minY), visible.maxY - height),
            width: width, height: height)
    }

    private static func isValid(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite && frame.origin.y.isFinite && frame.size.width.isFinite && frame.size.height.isFinite
            && frame.size.width > 0 && frame.size.height > 0
    }
}
