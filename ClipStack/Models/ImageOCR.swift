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
        guard let nsImage = NSImage(data: imageData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return ImageAnalysisResult(ocrText: nil, barcodes: [])
        }

        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.automaticallyDetectsLanguage = true
        textRequest.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]

        let barcodeRequest = VNDetectBarcodesRequest()

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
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
}
