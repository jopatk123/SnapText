import AppKit
import CoreGraphics
import CoreText
import SnapTextCore

@MainActor
enum Diagnostics {
    /// Exercises real Vision and overlay planning on generated images, without display or pasteboard access.
    static func run() async throws {
        let textImage = try fixture(text: "SNAPTEXT SAMPLE")
        let recognized = try await OCR.recognize(textImage)
        let joined = recognized.map(\.text).joined(separator: " ").uppercased()
        guard joined.contains("SNAPTEXT"), joined.contains("SAMPLE") else {
            throw Failure.check("Vision did not recognize the generated sample")
        }
        let blank = try fixture()
        let empty = try await OCR.recognize(blank)
        guard empty.isEmpty else { throw Failure.check("Vision returned text for a blank image") }

        let block = LocatedText(text: "Settings", frame: CGRect(x: 0.12, y: 0.28, width: 0.45, height: 0.31))
        let logical = CGSize(width: 360, height: 100)
        let planned = OverlayPlanner.plan(image: blank, blocks: [block], translated: ["设置"], size: logical)
        guard planned?.count == 1 else { throw Failure.check("Flat image should support an overlay") }
        let complex = try fixture(complex: true)
        guard OverlayPlanner.plan(image: complex, blocks: [block], translated: ["设置"], size: logical) == nil
        else { throw Failure.check("Nonuniform background should fall back to text") }
        let long = String(repeating: "Readable text that cannot fit. ", count: 80)
        guard OverlayPlanner.plan(image: blank, blocks: [block], translated: [long], size: logical) == nil
        else { throw Failure.check("Overflowing translations should fall back to text") }
    }

    private enum Failure: LocalizedError {
        case check(String)
        var errorDescription: String? {
            switch self { case .check(let message): message }
        }
    }

    private static func fixture(text: String? = nil, complex: Bool = false) throws -> CGImage {
        guard let context = CGContext(data: nil, width: 720, height: 200, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure.check("Could not initialize the fixture context") }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 720, height: 200))
        if complex {
            context.setFillColor(CGColor(gray: 0.15, alpha: 1))
            context.fill(CGRect(x: 210, y: 0, width: 510, height: 200))
        }
        if let text {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String):
                    CTFontCreateWithName("Helvetica" as CFString, 62, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
            ]))
            context.textPosition = CGPoint(x: 45, y: 74)
            CTLineDraw(line, context)
        }
        guard let image = context.makeImage() else { throw Failure.check("Could not render the fixture") }
        return image
    }
}
