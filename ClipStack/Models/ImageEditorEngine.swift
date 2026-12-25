import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Pure CoreImage / CoreGraphics image redaction (mosaic / Gaussian blur) and cropping engine.
enum ImageEditorEngine {
    private static let ciContext = CIContext()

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
