import CoreGraphics
import Foundation

public struct LocatedText: Equatable, Sendable {
    public var text: String
    /// Top-left origin, normalized to the screenshot.
    public var frame: CGRect
    public init(text: String, frame: CGRect) { self.text = text; self.frame = frame }
}

public enum TextLayout {
    /// Conservative grouping: only join nearby, left-aligned lines of a similar height.
    public static func paragraphs(from input: [LocatedText]) -> [LocatedText] {
        let bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        let ordered = input.compactMap { line -> LocatedText? in
            guard [line.frame.minX, line.frame.minY, line.frame.width, line.frame.height].allSatisfy(\.isFinite)
            else { return nil }
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let clamped = line.frame.intersection(bounds)
            guard !text.isEmpty, !clamped.isEmpty, !clamped.isNull else { return nil }
            return .init(text: text, frame: clamped)
        }.sorted {
            if $0.frame.midY == $1.frame.midY { return $0.frame.minX < $1.frame.minX }
            return $0.frame.midY < $1.frame.midY
        }
        var groups: [(block: LocatedText, last: CGRect)] = []
        for line in ordered {
            let rect = line.frame
            let match = groups.indices.reversed().first { index in
                let previous = groups[index].last
                let gap = rect.minY - previous.maxY
                let h = min(rect.height, previous.height)
                let overlap = min(previous.maxX, rect.maxX) - max(previous.minX, rect.minX)
                return gap >= -h * 0.15 && gap <= h * 0.8
                    && abs(rect.minX - previous.minX) <= min(0.035, h * 0.8)
                    && overlap >= min(rect.width, previous.width) * 0.55
                    && max(rect.height, previous.height) <= h * 1.5
            }
            if let match {
                groups[match].block.text += "\n" + line.text
                groups[match].block.frame = groups[match].block.frame.union(rect)
                groups[match].last = rect
            } else {
                groups.append((line, rect))
            }
        }
        return groups.map(\.block)
    }
}
