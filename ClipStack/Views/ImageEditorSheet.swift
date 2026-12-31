import AppKit
import SwiftUI

enum ImageEditTool: String, CaseIterable, Identifiable {
    case mosaic
    case blur
    case annotate
    case arrow
    case stepBadge
    case textCallout
    case crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mosaic: return L10n.text("打码", en: "Mosaic")
        case .blur: return L10n.text("模糊", en: "Blur")
        case .annotate: return L10n.text("红框", en: "Box")
        case .arrow: return L10n.text("箭头", en: "Arrow")
        case .stepBadge: return L10n.text("序号①②", en: "Steps")
        case .textCallout: return L10n.text("文字标", en: "Label")
        case .crop: return L10n.text("裁剪", en: "Crop")
        }
    }

    var icon: String {
        switch self {
        case .mosaic: return "square.grid.3x3.fill"
        case .blur: return "drop.halffull"
        case .annotate: return "rectangle.dashed"
        case .arrow: return "arrow.up.right"
        case .stepBadge: return "1.circle.fill"
        case .textCallout: return "text.bubble.fill"
        case .crop: return "crop"
        }
    }
}

struct ImageEditorSheet: View {
    let originalImage: NSImage
    let onCopyImage: (NSImage) -> Void
    let onSaveImage: (NSImage) -> Void
    var onPasteImage: ((NSImage) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var adaptiveVermilion: Color {
        colorScheme == .dark
            ? Color(red: 0.910, green: 0.420, blue: 0.365)
            : Color(red: 0.784, green: 0.235, blue: 0.180)
    }

    @State private var currentImage: NSImage
    @State private var history: [NSImage] = []
    @State private var stepHistory: [Int] = []
    @State private var nextStepNumber: Int = 1
    @State private var tool: ImageEditTool = .mosaic
    @State private var calloutText: String = "重点"
    @State private var canvasAspect: CanvasAspect = .original
    @State private var watermarkText: String = ""
    @State private var autoRedacting: Bool = false
    @State private var statusBanner: String?
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    init(
        originalImage: NSImage,
        onCopyImage: @escaping (NSImage) -> Void,
        onSaveImage: @escaping (NSImage) -> Void,
        onPasteImage: ((NSImage) -> Void)? = nil
    ) {
        self.originalImage = originalImage
        self.onCopyImage = onCopyImage
        self.onSaveImage = onSaveImage
        self.onPasteImage = onPasteImage
        _currentImage = State(initialValue: originalImage)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(L10n.text("截图轻量编辑", en: "Quick Image Editor"))
                    .font(.headline)
                Picker("", selection: $tool) {
                    ForEach(ImageEditTool.allCases) { item in
                        Label(item.title, systemImage: item.icon).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 490)

                Spacer()

                Button {
                    runAutoPrivacyRedact()
                } label: {
                    if autoRedacting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L10n.text("自动打码隐私", en: "Auto Redact"), systemImage: "eye.slash.fill")
                    }
                }
                .disabled(autoRedacting)
                .help(L10n.text("离线识别图中手机号、邮箱、身份证、金额与 API 密钥并自动打码", en: "Offline OCR auto-mosaic for phones, emails, IDs, prices & keys"))

                Button {
                    if let prev = history.popLast() {
                        currentImage = prev
                        if let prevStep = stepHistory.popLast() {
                            nextStepNumber = prevStep
                        }
                    }
                } label: {
                    Label(L10n.text("撤销", en: "Undo"), systemImage: "arrow.uturn.backward")
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(history.isEmpty)

                Button(L10n.text("还原原图", en: "Reset")) {
                    history.removeAll()
                    stepHistory.removeAll()
                    nextStepNumber = 1
                    currentImage = originalImage
                    statusBanner = nil
                }
                .disabled(history.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            HStack(spacing: 8) {
                Label(L10n.text("套壳", en: "Frame"), systemImage: "wand.and.stars")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(BeautifyPreset.allCases) { preset in
                    let (top, bottom) = preset.gradientColors
                    Button {
                        if let beautified = ImageEditorEngine.beautify(
                            image: currentImage,
                            preset: preset,
                            aspect: canvasAspect,
                            watermarkText: watermarkText
                        ) {
                            history.append(currentImage)
                            stepHistory.append(nextStepNumber)
                            currentImage = beautified
                            statusBanner = L10n.text("已应用「\(preset.title) · \(canvasAspect.title)」", en: "Applied \(preset.title)")
                        }
                    } label: {
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(LinearGradient(colors: [Color(nsColor: top), Color(nsColor: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 14, height: 14)
                                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: 0.6))
                            Text(preset.title)
                                .font(.system(size: 12))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Divider().frame(height: 16)
                Picker("", selection: $canvasAspect) {
                    ForEach(CanvasAspect.allCases) { aspect in
                        Text(aspect.title).tag(aspect)
                    }
                }
                .labelsHidden()
                .frame(width: 132)
                .controlSize(.small)
                TextField(L10n.text("底部落款（可选）", en: "Watermark (optional)"), text: $watermarkText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 130)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                GeometryReader { container in
                    let fitRect = aspectFitRect(imageSize: currentImage.size, in: container.size)
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: currentImage)
                            .resizable()
                            .frame(width: fitRect.width, height: fitRect.height)
                            .position(x: fitRect.midX, y: fitRect.midY)
                            .shadow(color: .black.opacity(0.18), radius: 8)

                        if tool == .arrow, let start = dragStart, let current = dragCurrent {
                            Path { path in
                                path.move(to: start)
                                path.addLine(to: current)
                            }
                            .stroke(Color(red: 0.784, green: 0.235, blue: 0.180), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        } else if let selection = currentSelectionRect(clampedTo: fitRect) {
                            Rectangle()
                                .fill(tool == .crop ? Color.accentColor.opacity(0.14) : Color.orange.opacity(0.20))
                                .overlay(
                                    Rectangle().strokeBorder(
                                        tool == .crop ? Color.accentColor : Color.orange,
                                        style: StrokeStyle(lineWidth: 2, dash: [5, 3])
                                    )
                                )
                                .frame(width: selection.width, height: selection.height)
                                .offset(x: selection.minX, y: selection.minY)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard tool != .stepBadge else { return }
                                if dragStart == nil { dragStart = value.startLocation }
                                dragCurrent = value.location
                            }
                            .onEnded { value in
                                if tool == .stepBadge {
                                    if fitRect.width > 0, fitRect.height > 0, fitRect.contains(value.location) {
                                        let normPt = CGPoint(
                                            x: (value.location.x - fitRect.minX) / fitRect.width,
                                            y: (value.location.y - fitRect.minY) / fitRect.height
                                        )
                                        if let stamped = ImageEditorEngine.applyStepBadge(to: currentImage, normalizedPoint: normPt, stepNumber: nextStepNumber) {
                                            history.append(currentImage)
                                            stepHistory.append(nextStepNumber)
                                            currentImage = stamped
                                            nextStepNumber += 1
                                        }
                                    }
                                } else if tool == .textCallout {
                                    if fitRect.width > 0, fitRect.height > 0, fitRect.contains(value.location) {
                                        let normPt = CGPoint(
                                            x: (value.location.x - fitRect.minX) / fitRect.width,
                                            y: (value.location.y - fitRect.minY) / fitRect.height
                                        )
                                        if let stamped = ImageEditorEngine.applyTextCallout(to: currentImage, normalizedPoint: normPt, text: calloutText) {
                                            history.append(currentImage)
                                            stepHistory.append(nextStepNumber)
                                            currentImage = stamped
                                        }
                                    }
                                } else if tool == .arrow, let start = dragStart, fitRect.width > 0, fitRect.height > 0 {
                                    let normStart = CGPoint(
                                        x: (start.x - fitRect.minX) / fitRect.width,
                                        y: (start.y - fitRect.minY) / fitRect.height
                                    )
                                    let normEnd = CGPoint(
                                        x: (value.location.x - fitRect.minX) / fitRect.width,
                                        y: (value.location.y - fitRect.minY) / fitRect.height
                                    )
                                    if let arrowed = ImageEditorEngine.applyArrow(to: currentImage, normalizedStart: normStart, normalizedEnd: normEnd) {
                                        history.append(currentImage)
                                        stepHistory.append(nextStepNumber)
                                        currentImage = arrowed
                                    }
                                } else if let rect = currentSelectionRect(clampedTo: fitRect),
                                   fitRect.width > 0, fitRect.height > 0 {
                                    let normalized = CGRect(
                                        x: (rect.minX - fitRect.minX) / fitRect.width,
                                        y: (rect.minY - fitRect.minY) / fitRect.height,
                                        width: rect.width / fitRect.width,
                                        height: rect.height / fitRect.height
                                    )
                                    applyEdit(normalizedRect: normalized)
                                }
                                dragStart = nil
                                dragCurrent = nil
                            }
                    )
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack(spacing: 12) {
                if tool == .textCallout {
                    TextField(L10n.text("输入批注文字后点击图片贴上", en: "Enter label text, then click image"), text: $calloutText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                } else if let statusBanner {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundStyle(adaptiveVermilion)
                } else {
                    Text(L10n.text("在图片上直接拖动或点击以应用「\(tool.title)」", en: "Drag or click directly on the image to apply \(tool.title)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.text("取消", en: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    sendEditedImageToMarkWrite()
                } label: {
                    Label(L10n.text("送墨写配图", en: "To MarkWrite"), systemImage: "doc.text.image")
                }
                .help(L10n.text("将当前打码/美化后的截图直接送入墨写素材箱，自动附离线识别图注", en: "Send edited screenshot straight to MarkWrite with OCR caption"))
                Button(L10n.text("复制图片", en: "Copy Image")) {
                    onCopyImage(currentImage)
                    dismiss()
                }
                if let onPasteImage {
                    Button(L10n.text("完成并粘贴", en: "Done & Paste")) {
                        onPasteImage(currentImage)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
                Button(L10n.text("保存覆盖原记录", en: "Save to History")) {
                    onSaveImage(currentImage)
                    dismiss()
                }
                .disabled(history.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 880, height: 580)
    }

    private func sendEditedImageToMarkWrite() {
        guard let tiff = currentImage.tiffRepresentation,
              let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipstack-mw-edit-\(UUID().uuidString.prefix(8)).png")
        guard (try? data.write(to: tmpURL, options: .atomic)) != nil else { return }
        statusBanner = L10n.text("正在送入墨写素材箱…", en: "Sending to MarkWrite…")
        Task.detached(priority: .userInitiated) {
            let ocrFirstLine = ImageOCR.recognizeText(from: data)?
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty })
            let caption = ocrFirstLine.map { String($0.prefix(60)) }
            await MainActor.run {
                if let url = LocalSuiteBridge.markWriteAppendURL(
                    text: caption,
                    imagePath: tmpURL.path,
                    source: "ClipStack 截图编辑"
                ) {
                    NSWorkspace.shared.open(url)
                    dismiss()
                } else {
                    statusBanner = L10n.text("未检测到墨写 MarkWrite", en: "MarkWrite not detected")
                }
            }
        }
    }

    private func runAutoPrivacyRedact() {
        guard let tiff = currentImage.tiffRepresentation,
              let data = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let snapshot = currentImage
        autoRedacting = true
        statusBanner = L10n.text("正在离线扫描敏感文字…", en: "Scanning sensitive text offline…")
        Task.detached(priority: .userInitiated) {
            let rects = ImageOCR.detectSensitiveRegions(imageData: data)
            var working = snapshot
            let block = max(10, min(snapshot.size.width, snapshot.size.height) / 36)
            for rect in rects {
                if let next = ImageEditorEngine.applyMosaic(to: working, normalizedRect: rect, blockScale: block) {
                    working = next
                }
            }
            let finalImage = working
            let count = rects.count
            await MainActor.run {
                autoRedacting = false
                if count == 0 {
                    statusBanner = L10n.text("未检测到手机号、邮箱、身份证或金额等敏感文字", en: "No phone, email, ID, or price detected")
                } else {
                    history.append(currentImage)
                    stepHistory.append(nextStepNumber)
                    currentImage = finalImage
                    statusBanner = L10n.text("已自动打码 \(count) 处隐私区域（可撤销）", en: "Auto-redacted \(count) sensitive regions")
                }
            }
        }
    }

    private func applyEdit(normalizedRect: CGRect) {
        let updated: NSImage?
        switch tool {
        case .mosaic:
            let block = max(10, min(currentImage.size.width, currentImage.size.height) / 36)
            updated = ImageEditorEngine.applyMosaic(to: currentImage, normalizedRect: normalizedRect, blockScale: block)
        case .blur:
            updated = ImageEditorEngine.applyGaussianBlur(to: currentImage, normalizedRect: normalizedRect, radius: 14)
        case .annotate:
            updated = ImageEditorEngine.applyHighlightBox(to: currentImage, normalizedRect: normalizedRect)
        case .arrow, .stepBadge, .textCallout:
            updated = nil
        case .crop:
            updated = ImageEditorEngine.crop(image: currentImage, normalizedRect: normalizedRect)
        }
        if let updated {
            history.append(currentImage)
            stepHistory.append(nextStepNumber)
            currentImage = updated
        }
    }

    private func aspectFitRect(imageSize: NSSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    private func currentSelectionRect(clampedTo fitRect: CGRect) -> CGRect? {
        guard let start = dragStart, let current = dragCurrent else { return nil }
        let x1 = min(max(fitRect.minX, start.x), fitRect.maxX)
        let y1 = min(max(fitRect.minY, start.y), fitRect.maxY)
        let x2 = min(max(fitRect.minX, current.x), fitRect.maxX)
        let y2 = min(max(fitRect.minY, current.y), fitRect.maxY)
        let rect = CGRect(x: min(x1, x2), y: min(y1, y2), width: abs(x2 - x1), height: abs(y2 - y1))
        return rect.width >= 6 && rect.height >= 6 ? rect : nil
    }
}
