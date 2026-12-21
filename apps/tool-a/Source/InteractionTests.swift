import Foundation
import CoreGraphics

@main
struct InteractionTests {
    static func main() {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) { precondition(condition(), message); checks += 1 }
        func offset(_ current: CGFloat = 0, x: CGFloat = 0, y: CGFloat, precise: Bool = true, width: CGFloat = 1000, viewport: CGFloat = 200) -> CGFloat {
            FilmstripScrolling.offset(current: current, deltaX: x, deltaY: y, precise: precise, contentWidth: width, viewportWidth: viewport)
        }
        check(offset(y: -40) == 40, "vertical trackpad scrolling moves the strip forward")
        check(offset(100, y: 40) == 60, "vertical reverse scrolling moves the strip backward")
        check(offset(x: -25, y: 0) == 25, "horizontal trackpad scrolling also works")
        check(offset(y: -1, precise: false) == 24, "mouse wheel detents produce a useful scroll distance")
        check(offset(790, y: -40) == 800, "scroll stops at the final thumbnail")
        check(offset(y: 40) == 0, "scroll stops at the first thumbnail")
        check(offset(y: -40, width: 100, viewport: 200) == 0, "short strips remain stable")
        check(offset(x: -30, y: 5) == 30, "diagonal trackpad gestures use the dominant direction")
        var detail = DetailTransform()
        detail.zoom(to: 2, anchor: CGPoint(x: 300, y: 200), viewport: CGSize(width: 400, height: 400), image: CGSize(width: 1200, height: 1200))
        check(detail.scale == 2 && detail.offset.width == -100, "large image zoom retains the detail under the cursor")
        let held = detail
        check(detail.scale == held.scale && detail.offset == held.offset, "zoom and pan remain fixed when input stops")
        detail.zoom(to: 1, anchor: CGPoint(x: 300, y: 200), viewport: CGSize(width: 400, height: 400), image: CGSize(width: 1200, height: 1200))
        check(detail.scale == 1 && detail.offset == .zero, "large image returns to fit without an offset")
        print("PASS: \(checks) wheel scrolling and image zoom checks.")
    }
}
