import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

struct TimestampInspection: Equatable {
    let rawValue: String
    let isMilliseconds: Bool
    let date: Date
    let localFormatted: String
    let iso8601UTC: String
}

struct JWTInspection: Equatable {
    let headerJSON: String
    let payloadJSON: String
    let expiresAt: Date?
    let isExpired: Bool
}

enum SmartContentInspector {
    private static let ciContext = CIContext()

    // MARK: - Unix Timestamp

    static func inspectTimestamp(_ text: String, timeZone: TimeZone = .current) -> TimestampInspection? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.allSatisfy(\.isASCII), trimmed.allSatisfy(\.isNumber) else { return nil }
        guard trimmed.count == 10 || trimmed.count == 13, let raw = Double(trimmed) else { return nil }

        let isMillis = trimmed.count == 13
        let seconds = isMillis ? raw / 1000.0 : raw
        // Reasonable modern range: 1990-01-01 .. 2100-01-01
        guard seconds >= 631_152_000, seconds <= 4_102_444_800 else { return nil }

        let date = Date(timeIntervalSince1970: seconds)
        let localFormatter = DateFormatter()
        localFormatter.locale = Locale(identifier: "en_US_POSIX")
        localFormatter.timeZone = timeZone
        localFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss (z)"

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        isoFormatter.formatOptions = [.withInternetDateTime]

        return TimestampInspection(
            rawValue: trimmed,
            isMilliseconds: isMillis,
            date: date,
            localFormatted: localFormatter.string(from: date),
            iso8601UTC: isoFormatter.string(from: date)
        )
    }

    // MARK: - JWT Decoder

    static func inspectJWT(_ text: String, now: Date = Date()) -> JWTInspection? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace) else { return nil }
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, !parts[2].isEmpty else { return nil }

        guard let headerData = decodeBase64URL(String(parts[0])),
              let payloadData = decodeBase64URL(String(parts[1])),
              let headerObj = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              let payloadObj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            return nil
        }

        guard let headerPretty = prettyJSONString(headerObj),
              let payloadPretty = prettyJSONString(payloadObj) else {
            return nil
        }

        var expiresAt: Date?
        if let exp = payloadObj["exp"] as? Double {
            expiresAt = Date(timeIntervalSince1970: exp)
        } else if let expInt = payloadObj["exp"] as? Int {
            expiresAt = Date(timeIntervalSince1970: Double(expInt))
        }

        return JWTInspection(
            headerJSON: headerPretty,
            payloadJSON: payloadPretty,
            expiresAt: expiresAt,
            isExpired: expiresAt.map { $0 < now } ?? false
        )
    }

    // MARK: - QR Code Generator

    static func generateQRCode(from text: String, size: CGFloat = 220) -> NSImage? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scale = max(1, floor(size / max(extent.width, extent.height)))
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = ciContext.createCGImage(transformed, from: transformed.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: transformed.extent.width, height: transformed.extent.height))
    }

    // MARK: - Helpers

    private static func decodeBase64URL(_ segment: String) -> Data? {
        var base64 = segment
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: base64)
    }

    private static func prettyJSONString(_ object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }
}
