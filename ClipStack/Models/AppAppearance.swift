import AppKit
import SwiftUI

enum AppThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L10n.text("跟随系统", en: "Follow System")
        case .light: return L10n.text("浅色模式", en: "Light")
        case .dark: return L10n.text("深色模式", en: "Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    @MainActor
    func apply() {
        NSApp?.appearance = nsAppearance
    }
}

enum AppAccentPalette: String, CaseIterable, Identifiable {
    case classic
    case indigo
    case emerald
    case amber
    case rose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return L10n.text("素序青金", en: "SuSuite Ultramarine")
        case .indigo: return L10n.text("深靛蓝", en: "Indigo")
        case .emerald: return L10n.text("翡翠绿", en: "Emerald")
        case .amber: return L10n.text("琥珀橙", en: "Amber")
        case .rose: return L10n.text("玫瑰红", en: "Rose")
        }
    }

    func tintColor(quick: Bool) -> Color {
        switch self {
        case .classic:
            return quick
                ? Color(nsColor: NSColor(srgbRed: 0.114, green: 0.435, blue: 0.886, alpha: 1))
                : Color(nsColor: NSColor(srgbRed: 0.114, green: 0.435, blue: 0.886, alpha: 1))
        case .indigo: return .indigo
        case .emerald: return Color(nsColor: NSColor(srgbRed: 0.08, green: 0.62, blue: 0.45, alpha: 1))
        case .amber: return Color(nsColor: NSColor(srgbRed: 0.85, green: 0.50, blue: 0.08, alpha: 1))
        case .rose: return Color(nsColor: NSColor(srgbRed: 0.84, green: 0.24, blue: 0.42, alpha: 1))
        }
    }
}

enum ListDensity: String, CaseIterable, Identifiable {
    case comfortable
    case compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .comfortable: return L10n.text("标准舒适", en: "Comfortable")
        case .compact: return L10n.text("紧凑高密", en: "Compact")
        }
    }

    func rowHeight(quick: Bool) -> CGFloat {
        switch self {
        case .comfortable: return quick ? 47 : 43
        case .compact: return quick ? 38 : 35
        }
    }

    func iconSize(quick: Bool) -> CGFloat {
        switch self {
        case .comfortable: return quick ? 29 : 32
        case .compact: return quick ? 24 : 26
        }
    }
}
