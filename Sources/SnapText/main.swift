import AppKit
import Darwin

MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    if CommandLine.arguments.dropFirst() == ["--self-test"] {
        application.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                try await Diagnostics.run()
                print("SnapText: Vision OCR, empty input, safe overlay and text fallback passed.")
                Darwin.exit(0)
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                Darwin.exit(1)
            }
        }
        application.run()
    } else {
        let delegate = SnapTextController()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
