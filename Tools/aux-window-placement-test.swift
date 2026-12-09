import CoreGraphics
import Foundation

@main
struct AuxWindowPlacementTests {
    static func main() throws {
        let primary = display("main", 0, 0, 1200, 800)
        let secondary = display("external", -1440, 200, 1440, 900)
        let frame = CGRect(x: -1310, y: 465, width: 720, height: 540)
        let saved = AuxWindowPlacement(frame: frame, on: secondary)!
        let restored = try JSONDecoder().decode(AuxWindowPlacement.self, from: JSONEncoder().encode(saved))
        expect(restored.restoredFrame(on: [primary, secondary]), frame, "restore on the same display")

        let relocated = display("external", 1200, -200, 1440, 900)
        expect(restored.restoredFrame(on: [primary, relocated]), CGRect(x: 1330, y: 65, width: 720, height: 540),
            "restore relative to the same display after rearranging it")
        expect(restored.restoredFrame(on: [primary]), CGRect(x: 240, y: 130, width: 720, height: 540),
            "center a window from a missing display on the primary display")

        let replacement = display("replacement", 0, 20, 600, 420)
        expect(restored.restoredFrame(on: [replacement]), replacement.visibleFrame,
            "shrink oversized windows to the full visible area of a smaller fallback display")
        let narrower = display("external", 1200, 30, 800, 570)
        expect(restored.restoredFrame(on: [primary, narrower]), CGRect(x: 1280, y: 30, width: 720, height: 540),
            "keep the saved display but clamp against both edges after a resolution change")

        let spanning = CGRect(x: -100, y: 600, width: 500, height: 300)
        expect(AuxWindowPlacement.fitting(spanning, in: primary.visibleFrame),
            CGRect(x: 0, y: 500, width: 500, height: 300), "pull a partly visible frame fully onto a display")
        expect(restored.restoredFrame(on: []), nil, "no frame when there are no displays")
        expect(AuxWindowPlacement.fitting(.zero, in: primary.visibleFrame), nil, "reject invalid frames")
        print("Aux window placement tests passed")
    }

    static func display(_ id: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat)
        -> AuxWindowPlacement.Display
    {
        AuxWindowPlacement.Display(id: id, visibleFrame: CGRect(x: x, y: y, width: width, height: height))
    }

    static func expect(_ actual: CGRect?, _ expected: CGRect?, _ message: String) {
        guard actual == expected else {
            print("FAIL: \(message) — got \(String(describing: actual)), expected \(String(describing: expected))")
            exit(1)
        }
    }
}
