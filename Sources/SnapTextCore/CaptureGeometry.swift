import CoreGraphics
import Foundation

public enum CaptureGeometry {
    /// AppKit selection coordinates are bottom-up; capture source coordinates are top-down.
    /// Selection stays on the display on which the drag began.
    public static func sourceRect(selection: CGRect, display: CGRect) -> CGRect? {
        guard !display.isEmpty, !display.isNull,
              [selection.minX, selection.minY, selection.width, selection.height,
               display.minX, display.minY, display.width, display.height].allSatisfy(\.isFinite)
        else { return nil }
        let crop = selection.standardized.intersection(display.standardized)
        guard !crop.isNull, crop.width >= 6, crop.height >= 6 else { return nil }
        return CGRect(x: crop.minX - display.minX, y: display.maxY - crop.maxY,
                      width: crop.width, height: crop.height)
    }

    public static func anchoredPanel(size: CGSize, target: CGRect, visible: CGRect) -> CGRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        let inset: CGFloat = 10
        let right = target.maxX + inset
        let left = target.minX - width - inset
        let below = target.minY - height - inset
        let above = target.maxY + inset
        func clamp(_ value: CGFloat, _ min: CGFloat, _ max: CGFloat) -> CGFloat {
            Swift.max(min, Swift.min(value, max))
        }
        let x = clamp(target.minX, visible.minX, visible.maxX - width)
        let top = clamp(target.maxY - height, visible.minY, visible.maxY - height)
        if right + width <= visible.maxX { return CGRect(x: right, y: top, width: width, height: height) }
        if left >= visible.minX { return CGRect(x: left, y: top, width: width, height: height) }
        if below >= visible.minY { return CGRect(x: x, y: below, width: width, height: height) }
        if above + height <= visible.maxY { return CGRect(x: x, y: above, width: width, height: height) }
        return CGRect(x: x, y: top, width: width, height: height)
    }
}
