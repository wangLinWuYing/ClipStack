import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Oriental porcelain & mineral glaze backdrop presets for one-click screenshot beautification.
enum BeautifyPreset: String, CaseIterable, Identifiable {
    case porcelain
    case indigoMist
    case warmApricot
    case inkStone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .porcelain: return L10n.text("素瓷", en: "Porcelain")
        case .indigoMist: return L10n.text("山湖", en: "Indigo")
        case .warmApricot: return L10n.text("暖柿", en: "Apricot")
        case .inkStone: return L10n.text("墨砚", en: "Ink")
        }
    }

    var gradientColors: (NSColor, NSColor) {
        switch self {
        case .porcelain:
            return (NSColor(calibratedRed: 0.969, green: 0.961, blue: 0.941, alpha: 1),
                    NSColor(calibratedRed: 0.918, green: 0.902, blue: 0.867, alpha: 1))
        case .indigoMist:
            return (NSColor(calibratedRed: 0.886, green: 0.925, blue: 0.949, alpha: 1),
                    NSColor(calibratedRed: 0.776, green: 0.855, blue: 0.902, alpha: 1))
        case .warmApricot:
            return (NSColor(calibratedRed: 0.988, green: 0.949, blue: 0.910, alpha: 1),
                    NSColor(calibratedRed: 0.957, green: 0.871, blue: 0.792, alpha: 1))
        case .inkStone:
            return (NSColor(calibratedRed: 0.192, green: 0.204, blue: 0.224, alpha: 1),
                    NSColor(calibratedRed: 0.118, green: 0.125, blue: 0.141, alpha: 1))
        }
    }
}

/// Aspect-ratio canvas targets for social publishing & article headers.
enum CanvasAspect: String, CaseIterable, Identifiable {
    case original
    case xiaohongshu3x4
    case wechatBanner235

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return L10n.text("原比例", en: "Original")
        case .xiaohongshu3x4: return L10n.text("3:4 小红书", en: "3:4 Card")
        case .wechatBanner235: return L10n.text("2.35:1 公众号头图", en: "2.35:1 Banner")
        }
    }

    var targetRatio: CGFloat? {
        switch self {
        case .original: return nil
        case .xiaohongshu3x4: return 3.0 / 4.0
        case .wechatBanner235: return 2.35
        }
    }
}

/// Pure CoreImage / CoreGraphics image redaction (mosaic / Gaussian blur), cropping, and beautify engine.
enum ImageEditorEngine {
    private static let ciContext = CIContext()

    /// Wraps `image` inside a padded porcelain/mineral-glaze canvas with smooth rounded corners, optional aspect ratio, and optional bottom watermark.
    static func beautify(
        image: NSImage,
        preset: BeautifyPreset = .porcelain,
        paddingRatio: CGFloat = 0.08,
        cornerRadius: CGFloat = 14,
        aspect: CanvasAspect = .original,
        watermarkText: String = ""
    ) -> NSImage? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { return nil }

        let pad = max(24, round(min(srcW, srcH) * max(0.03, min(paddingRatio, 0.25))))
        let cleanWatermark = watermarkText.trimmingCharacters(in: .whitespacesAndNewlines)
        let extraBottom: CGFloat = cleanWatermark.isEmpty ? 0 : max(28, round(min(srcW, srcH) * 0.045))
        var canvasWF = srcW + pad * 2
        var canvasHF = srcH + pad * 2 + extraBottom

        if let ratio = aspect.targetRatio {
            let currentRatio = canvasWF / max(1, canvasHF)
            if currentRatio < ratio {
                canvasWF = ceil(canvasHF * ratio)
            } else if currentRatio > ratio {
                canvasHF = ceil(canvasWF / ratio)
            }
        }

        let canvasW = Int(ceil(canvasWF))
        let canvasH = Int(ceil(canvasHF))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let (topColor, bottomColor) = preset.gradientColors
        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [topColor.cgColor, bottomColor.cgColor] as CFArray,
            locations: [0, 1]
        ) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(canvasH)),
                end: CGPoint(x: CGFloat(canvasW), y: 0),
                options: []
            )
        }

        let drawX = round((CGFloat(canvasW) - srcW) / 2)
        let drawY = round((CGFloat(canvasH) - srcH + extraBottom) / 2)
        let drawRect = CGRect(x: drawX, y: drawY, width: srcW, height: srcH)
        let clampedRadius = min(cornerRadius * (srcW / max(1, image.size.width)), min(srcW, srcH) * 0.12)
        let cardPath = CGPath(roundedRect: drawRect, cornerWidth: clampedRadius, cornerHeight: clampedRadius, transform: nil)

        // Natural soft elevation shadow
        ctx.saveGState()
        let shadowAlpha: CGFloat = preset == .inkStone ? 0.45 : 0.18
        ctx.setShadow(
            offset: CGSize(width: 0, height: -max(8, pad * 0.22)),
            blur: max(18, pad * 0.55),
            color: NSColor.black.withAlphaComponent(shadowAlpha).cgColor
        )
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.addPath(cardPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Clipped rounded screenshot
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()
        ctx.draw(cgImage, in: drawRect)
        ctx.restoreGState()

        if !cleanWatermark.isEmpty {
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            let fontSize = max(16, min(32, min(CGFloat(canvasW), CGFloat(canvasH)) * 0.024))
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            let color: NSColor = preset == .inkStone
                ? NSColor.white.withAlphaComponent(0.58)
                : NSColor(calibratedRed: 0.24, green: 0.25, blue: 0.28, alpha: 0.58)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
                .foregroundColor: color,
                .paragraphStyle: para
            ]
            let label = NSString(string: String(cleanWatermark.prefix(48)))
            let textH = label.size(withAttributes: attrs).height
            let textY = max(10, (drawY - textH) / 2)
            label.draw(in: NSRect(x: 24, y: textY, width: CGFloat(canvasW) - 48, height: textH + 4), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
        }

        guard let outputCG = ctx.makeImage() else { return nil }
        let scale = max(1, srcW / max(1, image.size.width))
        let logicalSize = NSSize(width: CGFloat(canvasW) / scale, height: CGFloat(canvasH) / scale)
        return NSImage(cgImage: outputCG, size: logicalSize)
    }

    /// Stitches 2...6 screenshots vertically onto a warm porcelain/mineral-glaze canvas (long screenshot).
    static func stitchVertical(
        images: [NSImage],
        preset: BeautifyPreset = .porcelain,
        gap: CGFloat = 24
    ) -> NSImage? {
        let cgs = images.compactMap(cgImage(from:))
        guard cgs.count >= 2 else { return nil }

        let targetW = CGFloat(cgs.map(\.width).max() ?? 0)
        guard targetW > 0 else { return nil }
        let scaledHeights = cgs.map { cg -> CGFloat in
            let ratio = targetW / max(1, CGFloat(cg.width))
            return round(CGFloat(cg.height) * ratio)
        }
        let pad = max(24, round(targetW * 0.045))
        let totalH = pad * 2 + scaledHeights.reduce(0, +) + gap * CGFloat(cgs.count - 1)
        let canvasW = Int(ceil(targetW + pad * 2))
        let canvasH = Int(ceil(totalH))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let (topColor, bottomColor) = preset.gradientColors
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: [topColor.cgColor, bottomColor.cgColor] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(canvasH)), end: CGPoint(x: CGFloat(canvasW), y: 0), options: [])
        }

        var cursorTop = CGFloat(canvasH) - pad
        let radius = min(14, targetW * 0.018)
        for (idx, cg) in cgs.enumerated() {
            let h = scaledHeights[idx]
            let rect = CGRect(x: pad, y: cursorTop - h, width: targetW, height: h)
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(cg, in: rect)
            ctx.restoreGState()
            cursorTop -= (h + gap)
        }

        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: canvasW, height: canvasH))
    }

    /// Stitches 2...6 screenshots side-by-side onto a warm porcelain/mineral-glaze canvas (Before / After comparison).
    static func stitchHorizontal(
        images: [NSImage],
        preset: BeautifyPreset = .porcelain,
        gap: CGFloat = 24
    ) -> NSImage? {
        let cgs = images.compactMap(cgImage(from:))
        guard cgs.count >= 2 else { return nil }

        let targetH = CGFloat(cgs.map(\.height).max() ?? 0)
        guard targetH > 0 else { return nil }
        let scaledWidths = cgs.map { cg -> CGFloat in
            let ratio = targetH / max(1, CGFloat(cg.height))
            return round(CGFloat(cg.width) * ratio)
        }
        let pad = max(24, round(targetH * 0.045))
        let totalW = pad * 2 + scaledWidths.reduce(0, +) + gap * CGFloat(cgs.count - 1)
        let canvasW = Int(ceil(totalW))
        let canvasH = Int(ceil(targetH + pad * 2))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: canvasW,
            height: canvasH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let (topColor, bottomColor) = preset.gradientColors
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: [topColor.cgColor, bottomColor.cgColor] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(canvasH)), end: CGPoint(x: CGFloat(canvasW), y: 0), options: [])
        }

        var cursorX = pad
        let radius = min(14, targetH * 0.018)
        for (idx, cg) in cgs.enumerated() {
            let w = scaledWidths[idx]
            let rect = CGRect(x: cursorX, y: pad, width: w, height: targetH)
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(cg, in: rect)
            ctx.restoreGState()
            cursorX += (w + gap)
        }

        guard let out = ctx.makeImage() else { return nil }
        return NSImage(cgImage: out, size: NSSize(width: canvasW, height: canvasH))
    }

    /// Applies pixelation mosaic strictly inside `normalizedRect` (top-left origin, 0...1 coordinates).
    static func applyMosaic(
        to image: NSImage,
        normalizedRect: CGRect,
        blockScale: CGFloat = 14
    ) -> NSImage? {
        applyRegionFilter(to: image, normalizedRect: normalizedRect) { ciImage in
            let filter = CIFilter.pixellate()
            filter.inputImage = ciImage.clampedToExtent()
            filter.scale = Float(max(4, blockScale))
            return filter.outputImage?.cropped(to: ciImage.extent)
        }
    }

    /// Applies Gaussian blur strictly inside `normalizedRect` (top-left origin, 0...1 coordinates).
    static func applyGaussianBlur(
        to image: NSImage,
        normalizedRect: CGRect,
        radius: CGFloat = 12
    ) -> NSImage? {
        applyRegionFilter(to: image, normalizedRect: normalizedRect) { ciImage in
            let filter = CIFilter.gaussianBlur()
            filter.inputImage = ciImage.clampedToExtent()
            filter.radius = Float(max(2, radius))
            return filter.outputImage?.cropped(to: ciImage.extent)
        }
    }

    /// Draws a crisp vermilion rounded focus box inside `normalizedRect` (top-left origin, 0...1 coordinates).
    static func applyHighlightBox(
        to image: NSImage,
        normalizedRect: CGRect,
        strokeColor: NSColor = NSColor(calibratedRed: 0.784, green: 0.235, blue: 0.180, alpha: 1)
    ) -> NSImage? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let clamped = clampNormalized(normalizedRect)
        guard clamped.width > 0.005, clamped.height > 0.005 else { return nil }

        let w = cgImage.width
        let h = cgImage.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let boxRect = CGRect(
            x: clamped.minX * CGFloat(w),
            y: (1.0 - clamped.maxY) * CGFloat(h),
            width: clamped.width * CGFloat(w),
            height: clamped.height * CGFloat(h)
        )
        let lineWidth = max(3, min(CGFloat(w), CGFloat(h)) * 0.0055)
        let corner = min(10, min(boxRect.width, boxRect.height) * 0.18)
        let path = CGPath(roundedRect: boxRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        ctx.saveGState()
        ctx.setStrokeColor(strokeColor.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        guard let outputCG = ctx.makeImage() else { return nil }
        return NSImage(cgImage: outputCG, size: image.size)
    }

    /// Stamps a crisp vermilion numbered step circle (`1`, `2`, `3`...) at `normalizedPoint` (top-left origin, 0...1).
    static func applyStepBadge(
        to image: NSImage,
        normalizedPoint: CGPoint,
        stepNumber: Int,
        fillColor: NSColor = NSColor(calibratedRed: 0.784, green: 0.235, blue: 0.180, alpha: 1)
    ) -> NSImage? {
        guard let cgImage = cgImage(from: image), stepNumber > 0 else { return nil }
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: w, height: h)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx

        let cg = ctx.cgContext
        cg.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let clampedX = min(max(0.02, normalizedPoint.x), 0.98)
        let clampedY = min(max(0.02, normalizedPoint.y), 0.98)
        let cx = clampedX * CGFloat(w)
        let cy = (1.0 - clampedY) * CGFloat(h)
        let diameter = max(28, min(68, min(CGFloat(w), CGFloat(h)) * 0.068))
        let circleRect = NSRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter)

        // Subtle white ring halo for crisp readability over dark & light screenshots
        NSColor.white.withAlphaComponent(0.95).setFill()
        NSBezierPath(ovalIn: circleRect.insetBy(dx: -2.5, dy: -2.5)).fill()

        fillColor.setFill()
        NSBezierPath(ovalIn: circleRect).fill()

        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let fontSize = diameter * (stepNumber >= 10 ? 0.48 : 0.56)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: NSColor.white,
            .paragraphStyle: para
        ]
        let label = NSString(string: "\(stepNumber)")
        let textH = label.size(withAttributes: attrs).height
        let textRect = NSRect(x: circleRect.minX, y: cy - textH / 2 - 1, width: diameter, height: textH + 2)
        label.draw(in: textRect, withAttributes: attrs)

        guard let outCG = rep.cgImage else { return nil }
        return NSImage(cgImage: outCG, size: image.size)
    }

    /// Draws a crisp vermilion directional arrow from `normalizedStart` to `normalizedEnd` (top-left origin, 0...1).
    static func applyArrow(
        to image: NSImage,
        normalizedStart: CGPoint,
        normalizedEnd: CGPoint,
        strokeColor: NSColor = NSColor(calibratedRed: 0.784, green: 0.235, blue: 0.180, alpha: 0.96)
    ) -> NSImage? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }

        let p1 = CGPoint(x: min(max(0, normalizedStart.x), 1) * CGFloat(w),
                         y: (1.0 - min(max(0, normalizedStart.y), 1)) * CGFloat(h))
        let p2 = CGPoint(x: min(max(0, normalizedEnd.x), 1) * CGFloat(w),
                         y: (1.0 - min(max(0, normalizedEnd.y), 1)) * CGFloat(h))
        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let length = hypot(dx, dy)
        guard length >= 8 else { return nil }

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: w, height: h)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        ctx.cgContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let lineWidth = max(4, min(11, min(CGFloat(w), CGFloat(h)) * 0.008))
        let headLen = max(18, lineWidth * 3.4)
        let angle = atan2(dy, dx)
        let shaftEnd = CGPoint(x: p2.x - cos(angle) * headLen * 0.65, y: p2.y - sin(angle) * headLen * 0.65)

        let shaft = NSBezierPath()
        shaft.move(to: p1)
        shaft.line(to: shaftEnd)
        shaft.lineWidth = lineWidth
        shaft.lineCapStyle = .round
        strokeColor.setStroke()
        shaft.stroke()

        let head = NSBezierPath()
        head.move(to: p2)
        head.line(to: CGPoint(x: p2.x - headLen * cos(angle - .pi / 6), y: p2.y - headLen * sin(angle - .pi / 6)))
        head.line(to: CGPoint(x: p2.x - headLen * cos(angle + .pi / 6), y: p2.y - headLen * sin(angle + .pi / 6)))
        head.close()
        strokeColor.setFill()
        head.fill()

        guard let outCG = rep.cgImage else { return nil }
        return NSImage(cgImage: outCG, size: image.size)
    }

    /// Stamps a crisp vermilion text callout pill at `normalizedPoint` (top-left origin, 0...1).
    static func applyTextCallout(
        to image: NSImage,
        normalizedPoint: CGPoint,
        text: String,
        fillColor: NSColor = NSColor(calibratedRed: 0.784, green: 0.235, blue: 0.180, alpha: 0.96)
    ) -> NSImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let cgImage = cgImage(from: image) else { return nil }
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: w, height: h)

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        ctx.cgContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let fontSize = max(18, min(42, min(CGFloat(w), CGFloat(h)) * 0.032))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let nsText = NSString(string: String(trimmed.prefix(40)))
        let textSize = nsText.size(withAttributes: attrs)
        let padX = fontSize * 0.65
        let padY = fontSize * 0.34
        let pillW = textSize.width + padX * 2
        let pillH = textSize.height + padY * 2

        let cx = min(max(0.05, normalizedPoint.x), 0.95) * CGFloat(w)
        let cy = (1.0 - min(max(0.05, normalizedPoint.y), 0.95)) * CGFloat(h)
        let pillX = min(max(8, cx - pillW / 2), max(8, CGFloat(w) - pillW - 8))
        let pillY = min(max(8, cy - pillH / 2), max(8, CGFloat(h) - pillH - 8))
        let pillRect = NSRect(x: pillX, y: pillY, width: pillW, height: pillH)

        NSColor.white.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect: pillRect.insetBy(dx: -2, dy: -2), xRadius: pillH / 2 + 2, yRadius: pillH / 2 + 2).fill()
        fillColor.setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: pillH / 2, yRadius: pillH / 2).fill()
        nsText.draw(at: NSPoint(x: pillRect.minX + padX, y: pillRect.minY + padY), withAttributes: attrs)

        guard let outCG = rep.cgImage else { return nil }
        return NSImage(cgImage: outCG, size: image.size)
    }

    /// Crops `image` to `normalizedRect` (top-left origin, 0...1 coordinates).
    static func crop(image: NSImage, normalizedRect: CGRect) -> NSImage? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let clamped = clampNormalized(normalizedRect)
        guard clamped.width > 0.01, clamped.height > 0.01 else { return nil }

        let pixelRect = CGRect(
            x: floor(clamped.minX * CGFloat(cgImage.width)),
            y: floor(clamped.minY * CGFloat(cgImage.height)),
            width: max(1, floor(clamped.width * CGFloat(cgImage.width))),
            height: max(1, floor(clamped.height * CGFloat(cgImage.height)))
        )
        guard let cropped = cgImage.cropping(to: pixelRect) else { return nil }
        let logicalSize = NSSize(
            width: max(1, round(image.size.width * clamped.width)),
            height: max(1, round(image.size.height * clamped.height))
        )
        return NSImage(cgImage: cropped, size: logicalSize)
    }

    private static func applyRegionFilter(
        to image: NSImage,
        normalizedRect: CGRect,
        transform: (CIImage) -> CIImage?
    ) -> NSImage? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let clamped = clampNormalized(normalizedRect)
        guard clamped.width > 0.005, clamped.height > 0.005 else { return nil }

        let baseCI = CIImage(cgImage: cgImage)
        guard let filteredCI = transform(baseCI) else { return nil }

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        // CoreImage uses bottom-left origin; convert from SwiftUI top-left normalized rect.
        let ciRect = CGRect(
            x: clamped.minX * width,
            y: (1.0 - clamped.maxY) * height,
            width: clamped.width * width,
            height: clamped.height * height
        )

        let region = filteredCI.cropped(to: ciRect)
        let composited = region.composited(over: baseCI)
        guard let outputCG = ciContext.createCGImage(composited, from: baseCI.extent) else { return nil }
        return NSImage(cgImage: outputCG, size: image.size)
    }

    private static func cgImage(from image: NSImage) -> CGImage? {
        if let direct = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return direct
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.cgImage
    }

    private static func clampNormalized(_ rect: CGRect) -> CGRect {
        let minX = min(max(0, rect.minX), 1)
        let minY = min(max(0, rect.minY), 1)
        let maxX = min(max(minX, rect.maxX), 1)
        let maxY = min(max(minY, rect.maxY), 1)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
