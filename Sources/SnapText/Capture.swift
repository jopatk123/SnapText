import AppKit
import ScreenCaptureKit
import SnapTextCore
import Vision

struct Selection {
    let screen: NSScreen
    let rect: CGRect
}

enum CaptureFailure: LocalizedError {
    case displayUnavailable, tooLarge
    var errorDescription: String? {
        switch self {
        case .displayUnavailable: "选中的显示器已不可用，请重新框选。"
        case .tooLarge: "选区太大，请缩小范围后重试。"
        }
    }
}

@MainActor
enum ScreenGrabber {
    static func capture(_ selection: Selection) async throws -> CGImage {
        let screen = selection.screen
        guard let identifier = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let rect = CaptureGeometry.sourceRect(selection: selection.rect, display: screen.frame)
        else { throw CaptureFailure.displayUnavailable }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == identifier.uint32Value })
        else { throw CaptureFailure.displayUnavailable }
        let ours = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ours, exceptingWindows: [])
        let scale = screen.backingScaleFactor
        let width = Int((rect.width * scale).rounded(.up))
        let height = Int((rect.height * scale).rounded(.up))
        guard width * height <= 48_000_000 else { throw CaptureFailure.tooLarge }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = width
        configuration.height = height
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }
}

enum OCR {
    static func recognize(_ image: CGImage) async throws -> [LocatedText] {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            let preferred = ["zh-Hans", "en-US", "zh-Hant", "ja-JP", "ko-KR"]
            if let supported = try? request.supportedRecognitionLanguages() {
                let languages = preferred.filter(supported.contains)
                if !languages.isEmpty { request.recognitionLanguages = languages }
            }
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            try Task.checkCancellation()
            let lines = (request.results ?? []).compactMap { result -> LocatedText? in
                guard let text = result.topCandidates(1).first?.string else { return nil }
                let b = result.boundingBox
                return LocatedText(text: text, frame: CGRect(x: b.minX, y: 1-b.maxY,
                                                              width: b.width, height: b.height))
            }
            return TextLayout.paragraphs(from: lines)
        }
        return try await withTaskCancellationHandler(operation: { try await worker.value },
                                                     onCancel: { worker.cancel() })
    }
}
