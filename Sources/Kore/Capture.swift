import AppKit
import ScreenCaptureKit

/// Screenshot of one screen region (global top-left coordinates) as PNG.
enum Capture {
    static let maxLongSide: CGFloat = 1568
    static let bundleID = "be.ohno.kore"

    static func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    @discardableResult static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static func png(of rect: CGRect, masking masked: [CGRect]) async throws -> Data? {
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
        guard let safe = blank(masked, in: image, showing: clipped) else { return nil }
        return NSBitmapImageRep(cgImage: safe).representation(using: .png, properties: [:])
    }

    /// Where `frames` (points, top-left origin) fall in an image of `region`, in bitmap
    /// coordinates (pixels, bottom-left origin), grown by 2 points to cover edges.
    static func maskRects(_ frames: [CGRect], region: CGRect, width: Int, height: Int) -> [CGRect] {
        let sx = CGFloat(width) / region.width, sy = CGFloat(height) / region.height
        return frames.compactMap { frame in
            let hit = frame.insetBy(dx: -2, dy: -2).intersection(region)
            guard !hit.isNull, !hit.isEmpty else { return nil }
            return CGRect(x: (hit.minX - region.minX) * sx, y: CGFloat(height) - (hit.maxY - region.minY) * sy,
                          width: hit.width * sx, height: hit.height * sy)
        }
    }

    /// Nil when the masking cannot be done, so the unmasked image is never used.
    private static func blank(_ frames: [CGRect], in image: CGImage, showing region: CGRect) -> CGImage? {
        let rects = maskRects(frames, region: region, width: image.width, height: image.height)
        if rects.isEmpty { return image }
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        rects.forEach { context.fill($0) }
        return context.makeImage()
    }

    private static func pixelScale(for id: CGDirectDisplayID) -> CGFloat {
        guard let mode = CGDisplayCopyDisplayMode(id), mode.width > 0 else { return 2 }
        return CGFloat(mode.pixelWidth) / CGFloat(mode.width)
    }
}
