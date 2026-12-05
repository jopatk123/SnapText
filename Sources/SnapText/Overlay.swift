import AppKit
import SnapTextCore

struct TextPatch {
    let frame: CGRect
    let background: NSColor
    let string: NSAttributedString
}

@MainActor
enum OverlayPlanner {
    /// Do not paint over an uncertain background or silently shrink beyond readability.
    static func plan(image: CGImage, blocks: [LocatedText], translated: [String],
                     size: CGSize) -> [TextPatch]? {
        guard blocks.count == translated.count, !blocks.isEmpty,
              blocks.count <= 32, size.width > 0, size.height > 0 else { return nil }
        let bounds = CGRect(origin: .zero, size: size)
        var patches: [TextPatch] = []
        for (block, value) in zip(blocks, translated) {
            let unit = block.frame
            let rect = CGRect(x: unit.minX*size.width, y: unit.minY*size.height,
                              width: unit.width*size.width, height: unit.height*size.height)
                .insetBy(dx: -2, dy: -2).intersection(bounds)
            guard rect.width >= 29, rect.height >= 14, !value.isEmpty,
                  !patches.contains(where: { $0.frame.intersects(rect) }),
                  let color = flatColor(around: rect, image: image, size: size)
            else { return nil }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byWordWrapping
            let lineCount = CGFloat(block.text.split(separator: "\n").count)
            let ideal = min(28, max(11, floor((rect.height-2)/max(1,lineCount)*0.76)))
            var rendered: NSAttributedString?
            for point in stride(from: ideal, through: 11, by: -1) {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: point),
                    .foregroundColor: color.luma > 0.47 ? NSColor.black : NSColor.white,
                    .paragraphStyle: style
                ]
                let text = NSAttributedString(string: value, attributes: attributes)
                let measured = text.boundingRect(with: CGSize(width: rect.width-4, height: 10_000),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading])
                if ceil(measured.height) <= rect.height - 2 && ceil(measured.width) <= rect.width - 4 {
                    rendered = text
                    break
                }
            }
            guard let rendered else { return nil }
            patches.append(TextPatch(frame: rect, background: color.nsColor, string: rendered))
        }
        return patches
    }

    private struct RGB {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        var luma: CGFloat { r*0.2126 + g*0.7152 + b*0.0722 }
        var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    }

    private static func flatColor(around rect: CGRect, image: CGImage, size: CGSize) -> RGB? {
        let points = [CGPoint(x:rect.minX,y:rect.minY), CGPoint(x:rect.midX,y:rect.minY),
                      CGPoint(x:rect.maxX,y:rect.minY), CGPoint(x:rect.minX,y:rect.midY),
                      CGPoint(x:rect.maxX,y:rect.midY), CGPoint(x:rect.minX,y:rect.maxY),
                      CGPoint(x:rect.midX,y:rect.maxY), CGPoint(x:rect.maxX,y:rect.maxY)]
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        var colors: [RGB] = []
        for point in points {
            let x = max(0, min(width-1, floor(point.x/size.width*width)))
            let y = max(0, min(height-1, floor(point.y/size.height*height)))
            guard let pixel = image.cropping(to: CGRect(x:x,y:y,width:1,height:1)) else { return nil }
            var channels = [UInt8](repeating: 0, count: 4)
            let drawn = channels.withUnsafeMutableBytes { bytes -> Bool in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let one = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                one.draw(pixel, in: CGRect(x:0,y:0,width:1,height:1))
                return true
            }
            guard drawn, channels[3] >= 250 else { return nil }
            colors.append(RGB(r:CGFloat(channels[0])/255,g:CGFloat(channels[1])/255,b:CGFloat(channels[2])/255))
        }
        let range = [colors.map(\.r),colors.map(\.g),colors.map(\.b)]
        guard range.allSatisfy({ ($0.max() ?? 1) - ($0.min() ?? 0) < 0.12 }) else { return nil }
        let first = colors[0]
        return first
    }
}

final class OverlayView: NSView {
    let image: NSImage
    let patches: [TextPatch]
    var showPatches = true { didSet { needsDisplay = true } }

    init(frame: CGRect, image: CGImage, patches: [TextPatch]) {
        self.image = NSImage(cgImage: image, size: frame.size)
        self.patches = patches
        super.init(frame: frame)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: CGRect) {
        image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1,
                   respectFlipped: true, hints: nil)
        guard showPatches else { return }
        for patch in patches {
            patch.background.setFill()
            NSBezierPath(rect: patch.frame).fill()
            patch.string.draw(with: patch.frame.insetBy(dx: 2, dy: 1),
                              options: [.usesLineFragmentOrigin, .usesFontLeading])
        }
    }
}
