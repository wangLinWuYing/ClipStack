import AppKit
import Foundation
import Vision

struct ImageAnalysisResult: Sendable {
    let ocrText: String?
    let barcodes: [String]
}

enum ImageOCR {
    /// Performs offline text recognition and QR/barcode detection using Apple's native Vision framework.
    static func analyze(imageData: Data) -> ImageAnalysisResult {
        guard !imageData.isEmpty else {
            return ImageAnalysisResult(ocrText: nil, barcodes: [])
        }

        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.automaticallyDetectsLanguage = true
        textRequest.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

        let barcodeRequest = VNDetectBarcodesRequest()

        let handler = VNImageRequestHandler(data: imageData, options: [:])
        try? handler.perform([textRequest, barcodeRequest])

        let lines = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let joinedText = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        var seen = Set<String>()
        let barcodes = (barcodeRequest.results ?? []).compactMap { obs -> String? in
            guard let payload = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !payload.isEmpty,
                  seen.insert(payload).inserted else {
                return nil
            }
            return payload
        }

        return ImageAnalysisResult(
            ocrText: joinedText.isEmpty ? nil : joinedText,
            barcodes: barcodes
        )
    }

    static func recognizeText(from imageData: Data) -> String? {
        analyze(imageData: imageData).ocrText
    }

    static func detectBarcodes(from imageData: Data) -> [String] {
        analyze(imageData: imageData).barcodes
    }

    private static let sensitivePatterns: [NSRegularExpression] = {
        let raw = [
            #"(?<!\d)1[3-9]\d{9}(?!\d)"#,                                  // 中国大陆手机号
            #"(?<!\d)\d{17}[\dXx](?!\d)"#,                                // 18 位身份证号
            #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,           // 邮箱地址
            #"(?<!\d)(?:\d{4}[ -]?){3,4}\d{3,4}(?!\d)"#,                  // 银行卡/订单长数字串（15-19 位）
            #"[¥￥$€£]\s?\d[\d,]*(?:\.\d{1,2})?"#,                         // 金额
            #"\b(?:sk-[A-Za-z0-9_-]{12,}|ghp_[A-Za-z0-9]{16,}|AKIA[0-9A-Z]{12,})\b"# // API 密钥
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0, options: []) }
    }()

    /// 判断一段文本是否包含手机号、邮箱、身份证号、银行卡、金额或常见 API 密钥。
    static func containsSensitiveData(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        return sensitivePatterns.contains { $0.firstMatch(in: trimmed, options: [], range: range) != nil }
    }

    /// 离线扫描图片中的敏感信息行，返回顶部原点（0...1）归一化矩形区域供一键打码使用。
    static func detectSensitiveRegions(imageData: Data) -> [CGRect] {
        guard !imageData.isEmpty else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

        let handler = VNImageRequestHandler(data: imageData, options: [:])
        try? handler.perform([request])

        var regions: [CGRect] = []
        for obs in request.results ?? [] {
            guard let candidate = obs.topCandidates(1).first else { continue }
            guard containsSensitiveData(candidate.string) else { continue }
            // Vision 使用左下角原点；转换为 SwiftUI / ImageEditorEngine 统一的左上角原点，并略微外扩防止露边。
            let box = obs.boundingBox
            let padX: CGFloat = 0.008
            let padY: CGFloat = 0.006
            let minX = max(0, box.minX - padX)
            let minY = max(0, (1.0 - box.maxY) - padY)
            let maxX = min(1, box.maxX + padX)
            let maxY = min(1, (1.0 - box.minY) + padY)
            let rect = CGRect(x: minX, y: minY, width: max(0.01, maxX - minX), height: max(0.01, maxY - minY))
            regions.append(rect)
        }
        return regions
    }
}
