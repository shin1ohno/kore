import AppKit
import ScreenCaptureKit

/// Screenshot of one screen region (global top-left coordinates) as PNG.
enum Capture {
    static let maxLongSide: CGFloat = 1568
    static let bundleID = "be.ohno.kore"

    static func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    @discardableResult static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func png(of rect: CGRect) async throws -> Data? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mid = CGPoint(x: rect.midX, y: rect.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(mid) }) ?? content.displays.first
        else { return nil }
        let clipped = rect.intersection(display.frame)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return nil }

        let own = content.windows.filter { $0.owningApplication?.bundleIdentifier == bundleID }
        let filter = SCContentFilter(display: display, excludingWindows: own)
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = clipped.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let scale = pixelScale(for: display.displayID)
        let fit = min(1, maxLongSide / (max(clipped.width, clipped.height) * scale))
        cfg.width = max(1, Int(clipped.width * scale * fit))
        cfg.height = max(1, Int(clipped.height * scale * fit))
        cfg.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private static func pixelScale(for id: CGDirectDisplayID) -> CGFloat {
        guard let mode = CGDisplayCopyDisplayMode(id), mode.width > 0 else { return 2 }
        return CGFloat(mode.pixelWidth) / CGFloat(mode.width)
    }
}
