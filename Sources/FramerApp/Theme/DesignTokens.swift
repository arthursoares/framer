import SwiftUI

// MARK: - Color Tokens

extension Color {
    // Surface hierarchy
    static let surface0 = Color(red: 14/255, green: 14/255, blue: 16/255)   // #0E0E10
    static let surface1 = Color(red: 20/255, green: 20/255, blue: 22/255)   // #141416
    static let surface2 = Color(red: 26/255, green: 26/255, blue: 30/255)   // #1A1A1E
    static let surface3 = Color(red: 34/255, green: 34/255, blue: 38/255)   // #222226
    static let surface4 = Color(red: 42/255, green: 42/255, blue: 47/255)   // #2A2A2F

    // Text hierarchy
    static let text0 = Color(red: 240/255, green: 237/255, blue: 232/255)   // #F0EDE8
    static let text1 = Color(red: 184/255, green: 180/255, blue: 173/255)   // #B8B4AD
    static let text2 = Color(red: 166/255, green: 161/255, blue: 152/255)   // #A6A198
    static let text3 = Color(red: 150/255, green: 146/255, blue: 139/255)   // #96928B

    // Accent (warm amber)
    static let accent = Color(red: 212/255, green: 149/255, blue: 106/255)  // #D4956A
    static let accentDim = Color(red: 160/255, green: 104/255, blue: 64/255) // #A06840
    static let accentGlow = Color(red: 212/255, green: 149/255, blue: 106/255).opacity(0.08)
    static let accentSubtle = Color(red: 212/255, green: 149/255, blue: 106/255).opacity(0.15)

    // Functional
    static let success = Color(red: 94/255, green: 159/255, blue: 109/255)  // #5E9F6D
    static let error = Color(red: 199/255, green: 93/255, blue: 93/255)     // #C75D5D
    /// Error *text*: lighter than `error` so small copy clears WCAG 4.5:1.
    /// `error` is only 4.26:1 on surface2; `errorText` is 5.98:1 on surface2
    /// and ≥4.92:1 on every app surface (surface0–4). Icons/fills keep `error`.
    static let errorText = Color(red: 224/255, green: 122/255, blue: 122/255) // #E07A7A

    // Border
    static let borderDefault = Color.white.opacity(0.06)
    static let borderActive = Color.white.opacity(0.12)
}

// MARK: - Typography

enum AppFont {
    /// Atkinson Hyperlegible for UI text
    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold: name = "AtkinsonHyperlegibleNext-Bold"
        case .semibold: name = "AtkinsonHyperlegibleNext-SemiBold"
        case .medium: name = "AtkinsonHyperlegibleNext-Medium"
        default: name = "AtkinsonHyperlegibleNext-Regular"
        }
        return .custom(name, size: size)
    }

    /// Source Code Pro for data values
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .medium, .semibold, .bold: name = "SourceCodePro-Medium"
        default: name = "SourceCodePro-Regular"
        }
        return .custom(name, size: size)
    }

    // Presets for common uses
    static let sectionHeader = body(10, weight: .semibold)
    static let layerName = body(12, weight: .medium)
    static let controlLabel = body(11)
    static let buttonText = body(11, weight: .semibold)
    static let toggleLabel = body(10, weight: .semibold)

    static let exifChip = mono(10)
    static let hexValue = mono(10)
    static let templateToken = mono(9)
    static let badgeSummary = mono(9)
    static let numericInput = mono(10)
    static let photoCount = mono(10)
    static let brandTitle = mono(12)
}

// MARK: - Spacing

enum Spacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 10
    static let lg: CGFloat = 14
    static let xl: CGFloat = 16
}

// MARK: - Corner Radius

enum CornerRadius {
    static let sm: CGFloat = 4
    static let md: CGFloat = 6
    static let lg: CGFloat = 10
}
