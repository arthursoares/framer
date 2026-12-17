import Foundation
import CoreGraphics

// MARK: - LayerFill

public struct GradientParams: Codable, Equatable, Sendable {
    public var saturationShift: Double  // -50...+50, default 0
    public var lightnessShift: Double   // -50...+50, default 0

    public init(saturationShift: Double = 0, lightnessShift: Double = 0) {
        self.saturationShift = saturationShift
        self.lightnessShift = lightnessShift
    }

    public static let none = GradientParams()
}

public enum LayerFill: Codable, Equatable, Sendable {
    case color(CodableColor)
    case dominantColor(GradientParams = GradientParams())
    case gradientLinear(GradientParams = GradientParams())
    case gradientRadial(GradientParams = GradientParams())

    private enum CodingKeys: String, CodingKey {
        case type, color, gradientParams
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "color":
            let c = try container.decode(CodableColor.self, forKey: .color)
            self = .color(c)
        case "dominant":
            let params = try container.decodeIfPresent(GradientParams.self, forKey: .gradientParams) ?? GradientParams()
            self = .dominantColor(params)
        case "gradient_linear":
            let params = try container.decodeIfPresent(GradientParams.self, forKey: .gradientParams) ?? GradientParams()
            self = .gradientLinear(params)
        case "gradient_radial":
            let params = try container.decodeIfPresent(GradientParams.self, forKey: .gradientParams) ?? GradientParams()
            self = .gradientRadial(params)
        default:
            self = .color(.white)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .color(let c):
            try container.encode("color", forKey: .type)
            try container.encode(c, forKey: .color)
        case .dominantColor(let params):
            try container.encode("dominant", forKey: .type)
            try container.encode(params, forKey: .gradientParams)
        case .gradientLinear(let params):
            try container.encode("gradient_linear", forKey: .type)
            try container.encode(params, forKey: .gradientParams)
        case .gradientRadial(let params):
            try container.encode("gradient_radial", forKey: .type)
            try container.encode(params, forKey: .gradientParams)
        }
    }

    /// Whether this fill is a gradient variant (linear or radial).
    public var isGradient: Bool {
        switch self {
        case .gradientLinear, .gradientRadial: return true
        default: return false
        }
    }

    /// Whether this fill uses dominant color extraction.
    public var isDominant: Bool {
        switch self {
        case .dominantColor, .gradientLinear, .gradientRadial: return true
        default: return false
        }
    }

    /// The color adjustment parameters, if available.
    public var gradientParams: GradientParams? {
        switch self {
        case .dominantColor(let p), .gradientLinear(let p), .gradientRadial(let p): return p
        default: return nil
        }
    }
}

// MARK: - Layer Params

public struct BorderLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var thickness: BorderSize
    public var color: CodableColor

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        thickness: BorderSize = .pixels(20),
        color: CodableColor = .white
    ) {
        self.id = id
        self.enabled = enabled
        self.thickness = thickness
        self.color = color
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, thickness, color
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            thickness: try container.decode(BorderSize.self, forKey: .thickness),
            color: try container.decode(CodableColor.self, forKey: .color)
        )
    }
}

public struct PaddingLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var thickness: Int
    public var fill: LayerFill

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        thickness: Int = 150,
        fill: LayerFill = .color(.white)
    ) {
        self.id = id
        self.enabled = enabled
        self.thickness = thickness
        self.fill = fill
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, thickness, fill
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            thickness: try container.decode(Int.self, forKey: .thickness),
            fill: try container.decode(LayerFill.self, forKey: .fill)
        )
    }
}

public struct CanvasLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var width: Int
    public var height: Int
    public var fill: LayerFill

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        width: Int = 1080,
        height: Int = 1350,
        fill: LayerFill = .color(.white)
    ) {
        self.id = id
        self.enabled = enabled
        self.width = width
        self.height = height
        self.fill = fill
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, width, height, fill
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            width: try container.decode(Int.self, forKey: .width),
            height: try container.decode(Int.self, forKey: .height),
            fill: try container.decode(LayerFill.self, forKey: .fill)
        )
    }
}

public struct ResizeLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var maxWidth: Int
    public var maxHeight: Int

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        maxWidth: Int = 1000,
        maxHeight: Int = 1000
    ) {
        self.id = id
        self.enabled = enabled
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, maxWidth, maxHeight
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            maxWidth: try container.decode(Int.self, forKey: .maxWidth),
            maxHeight: try container.decode(Int.self, forKey: .maxHeight)
        )
    }
}

/// Categories for texture overlays, distinguishing border frames from surface textures.
public enum OverlayKind: String, Codable, CaseIterable, Sendable {
    case frame      // Film edges, Polaroid borders, darkroom frames
    case dust       // Scratches, film dust, surface grime
    case lightLeak  // Light leak effects
    case wetPlate   // Tintype / wet plate collodion

    public var label: String {
        switch self {
        case .frame: return "Frame"
        case .dust: return "Dust & Scratches"
        case .lightLeak: return "Light Leak"
        case .wetPlate: return "Wet Plate"
        }
    }

    /// SF Symbol for the layer row and the add-layer menu. Distinct per kind
    /// (Light Leak previously used a warning-style triangle badge).
    public var menuIcon: String {
        switch self {
        case .frame: return "photo.artframe"
        case .dust: return "sparkles"
        case .lightLeak: return "sun.max"
        case .wetPlate: return "drop.halffull"
        }
    }

    /// File name prefix used to auto-categorize discovered overlays.
    public var filePrefix: String {
        switch self {
        case .frame: return "frame"
        case .dust: return "dirt"
        case .lightLeak: return "leak"
        case .wetPlate: return "plate"
        }
    }

    /// Categorize a filename stem into an overlay kind.
    public static func from(filename: String) -> OverlayKind {
        let lower = filename.lowercased()
        if lower.hasPrefix("dirt") { return .dust }
        if lower.hasPrefix("leak") { return .lightLeak }
        if lower.hasPrefix("plate") { return .wetPlate }
        return .frame
    }
}

/// Blend mode for compositing overlays onto the photo.
public enum OverlayBlendMode: String, Codable, CaseIterable, Sendable {
    case normal     // Luminance-deviation alpha composite (default for frames, dust)
    case screen     // Additive: 1-(1-base)(1-overlay) — only lightens (light leaks)
    case softLight  // Subtle contrast shift (wet plate, film grain)
    case multiply   // Darkening: base × overlay (vignettes, burn edges)

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .screen: return "Screen"
        case .softLight: return "Soft Light"
        case .multiply: return "Multiply"
        }
    }

    /// Recommended default blend mode for each overlay kind.
    public static func defaultFor(_ kind: OverlayKind) -> OverlayBlendMode {
        switch kind {
        case .frame: return .normal
        case .dust: return .normal
        case .lightLeak: return .screen
        case .wetPlate: return .softLight
        }
    }
}

public struct OverlayLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var overlayName: String
    public var kind: OverlayKind
    public var blendMode: OverlayBlendMode
    public var opacity: Double

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        overlayName: String = "",
        kind: OverlayKind = .frame,
        blendMode: OverlayBlendMode? = nil,
        opacity: Double = 100
    ) {
        self.id = id
        self.enabled = enabled
        self.overlayName = overlayName
        self.kind = kind
        self.blendMode = blendMode ?? OverlayBlendMode.defaultFor(kind)
        self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, overlayName, kind, blendMode, opacity
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            overlayName: try container.decode(String.self, forKey: .overlayName),
            kind: try container.decode(OverlayKind.self, forKey: .kind),
            blendMode: try container.decodeIfPresent(OverlayBlendMode.self, forKey: .blendMode),
            opacity: try container.decode(Double.self, forKey: .opacity)
        )
    }
}

// MARK: - Orientation

public enum OrientationTarget: String, Codable, CaseIterable, Sendable {
    case landscape
    case portrait
}

public struct OrientationLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var target: OrientationTarget

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        target: OrientationTarget = .landscape
    ) {
        self.id = id
        self.enabled = enabled
        self.target = target
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, target
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            target: try container.decode(OrientationTarget.self, forKey: .target)
        )
    }
}

// MARK: - Caption

public enum CaptionColorMode: Codable, Equatable, Sendable {
    case fixed(CodableColor)
    case dominant(saturationShift: Double = 0, lightnessShift: Double = 0)
    case dominantInverted(saturationShift: Double = 0, lightnessShift: Double = 0)

    private enum CodingKeys: String, CodingKey {
        case type, color, saturationShift, lightnessShift
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "fixed":
            let c = try container.decode(CodableColor.self, forKey: .color)
            self = .fixed(c)
        case "dominant":
            let sat = try container.decodeIfPresent(Double.self, forKey: .saturationShift) ?? 0
            let light = try container.decodeIfPresent(Double.self, forKey: .lightnessShift) ?? 0
            self = .dominant(saturationShift: sat, lightnessShift: light)
        case "dominantInverted":
            let sat = try container.decodeIfPresent(Double.self, forKey: .saturationShift) ?? 0
            let light = try container.decodeIfPresent(Double.self, forKey: .lightnessShift) ?? 0
            self = .dominantInverted(saturationShift: sat, lightnessShift: light)
        default:
            self = .fixed(.black)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fixed(let c):
            try container.encode("fixed", forKey: .type)
            try container.encode(c, forKey: .color)
        case .dominant(let sat, let light):
            try container.encode("dominant", forKey: .type)
            if sat != 0 { try container.encode(sat, forKey: .saturationShift) }
            if light != 0 { try container.encode(light, forKey: .lightnessShift) }
        case .dominantInverted(let sat, let light):
            try container.encode("dominantInverted", forKey: .type)
            if sat != 0 { try container.encode(sat, forKey: .saturationShift) }
            if light != 0 { try container.encode(light, forKey: .lightnessShift) }
        }
    }
}

public struct CaptionLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var mode: CaptionMode
    public var fontName: String
    public var fontSize: FontSize
    public var fontStyle: FontStyle
    public var fontColorMode: CaptionColorMode
    public var alignment: CaptionAlignment
    public var position: CaptionPosition
    public var offsetX: Int
    public var offsetY: Int

    /// Convenience accessor for backward compatibility.
    public var fontColor: CodableColor {
        get {
            if case .fixed(let c) = fontColorMode { return c }
            return .black
        }
        set { fontColorMode = .fixed(newValue) }
    }

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        mode: CaptionMode = .template(" - {{mon}} '{{year2}} -"),
        fontName: String = "Courier New",
        fontSize: FontSize = .auto,
        fontStyle: FontStyle = [],
        fontColor: CodableColor = .black,
        fontColorMode: CaptionColorMode? = nil,
        alignment: CaptionAlignment = .center,
        position: CaptionPosition = .bottom,
        offsetX: Int = 0,
        offsetY: Int = 0
    ) {
        self.id = id
        self.enabled = enabled
        self.mode = mode
        self.fontName = fontName
        self.fontSize = fontSize
        self.fontStyle = fontStyle
        self.fontColorMode = fontColorMode ?? .fixed(fontColor)
        self.alignment = alignment
        self.position = position
        self.offsetX = offsetX
        self.offsetY = offsetY
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, mode, fontName, fontSize, fontStyle, fontColor, fontColorMode
        case alignment, position, offsetX, offsetY
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        mode = try container.decode(CaptionMode.self, forKey: .mode)
        fontName = try container.decode(String.self, forKey: .fontName)
        fontSize = try container.decode(FontSize.self, forKey: .fontSize)
        fontStyle = try container.decode(FontStyle.self, forKey: .fontStyle)
        alignment = try container.decode(CaptionAlignment.self, forKey: .alignment)
        position = try container.decode(CaptionPosition.self, forKey: .position)
        offsetX = try container.decodeIfPresent(Int.self, forKey: .offsetX) ?? 0
        offsetY = try container.decodeIfPresent(Int.self, forKey: .offsetY) ?? 0

        // Prefer new fontColorMode; fall back to legacy fontColor field
        if let fcm = try? container.decode(CaptionColorMode.self, forKey: .fontColorMode) {
            fontColorMode = fcm
        } else {
            let c = try container.decodeIfPresent(CodableColor.self, forKey: .fontColor) ?? .black
            fontColorMode = .fixed(c)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(mode, forKey: .mode)
        try container.encode(fontName, forKey: .fontName)
        try container.encode(fontSize, forKey: .fontSize)
        try container.encode(fontStyle, forKey: .fontStyle)
        try container.encode(fontColorMode, forKey: .fontColorMode)
        try container.encode(alignment, forKey: .alignment)
        try container.encode(position, forKey: .position)
        try container.encode(offsetX, forKey: .offsetX)
        try container.encode(offsetY, forKey: .offsetY)
    }
}

// MARK: - Dither

public enum DitherAlgorithm: String, Codable, Sendable, CaseIterable {
    case bayer
    case floydSteinberg
    case atkinson
    case blueNoise
    case artisticDrip
    case halftone
    case stucki
    case whiteNoise
    case riemersma
    // Added in the dither-extensions pass — see grainrad/notes/dithering.md.
    // All Codable raw values match the `case` name so old YAML keeps loading
    // and new YAML can opt in without a migration.
    case sierra
    case sierraTwoRow
    case sierraLite
    case jarvisJudiceNinke
    case burkes
    case interleavedGradientNoise
    case cmykHalftone

    public var label: String {
        switch self {
        case .bayer: return "Bayer"
        case .floydSteinberg: return "Floyd-Steinberg"
        case .atkinson: return "Atkinson"
        case .blueNoise: return "Blue Noise"
        case .artisticDrip: return "Artistic Drip"
        case .halftone: return "Halftone"
        case .stucki: return "Stucki"
        case .whiteNoise: return "White Noise"
        case .riemersma: return "Riemersma"
        case .sierra: return "Sierra"
        case .sierraTwoRow: return "Sierra Two-Row"
        case .sierraLite: return "Sierra Lite"
        case .jarvisJudiceNinke: return "Jarvis-Judice-Ninke"
        case .burkes: return "Burkes"
        case .interleavedGradientNoise: return "Interleaved Gradient Noise"
        case .cmykHalftone: return "CMYK Halftone"
        }
    }

    /// Whether this algorithm uses error diffusion (benefits from serpentine scanning).
    public var isErrorDiffusion: Bool {
        switch self {
        case .floydSteinberg, .atkinson, .artisticDrip, .stucki, .riemersma,
             .sierra, .sierraTwoRow, .sierraLite, .jarvisJudiceNinke, .burkes:
            return true
        default:
            return false
        }
    }
}

public enum DitherColorMode: Codable, Equatable, Sendable {
    case bw
    case twoTone(foreground: CodableColor, background: CodableColor)
    /// Two-tone using the two most dominant high-contrast colors from the image.
    case dominantTwoTone(flipped: Bool, saturationShift: Double = 0, lightnessShift: Double = 0)
    case color(levels: Int)
    /// Quantize against an arbitrary palette (e.g. GameBoy / NES / C64 looks).
    /// Capped at MAX_PALETTE_COLORS to fit in a single uniform upload.
    case palette([CodableColor])

    public static let MAX_PALETTE_COLORS = 16

    private enum CodingKeys: String, CodingKey {
        case type, foreground, background, levels, flipped, saturationShift, lightnessShift
        case palette
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "bw": self = .bw
        case "twoTone":
            let fg = try container.decode(CodableColor.self, forKey: .foreground)
            let bg = try container.decode(CodableColor.self, forKey: .background)
            self = .twoTone(foreground: fg, background: bg)
        case "dominantTwoTone":
            let flipped = try container.decodeIfPresent(Bool.self, forKey: .flipped) ?? false
            let sat = try container.decodeIfPresent(Double.self, forKey: .saturationShift) ?? 0
            let light = try container.decodeIfPresent(Double.self, forKey: .lightnessShift) ?? 0
            self = .dominantTwoTone(flipped: flipped, saturationShift: sat, lightnessShift: light)
        case "color":
            let levels = try container.decode(Int.self, forKey: .levels)
            self = .color(levels: levels)
        case "palette":
            let raw = try container.decodeIfPresent([CodableColor].self, forKey: .palette) ?? []
            // Drop empty palettes silently (back to bw) so a malformed YAML
            // doesn't bring down the renderer; truncate too-long palettes to
            // the uniform's hard cap.
            if raw.isEmpty {
                self = .bw
            } else {
                let capped = raw.prefix(DitherColorMode.MAX_PALETTE_COLORS).map { $0 }
                self = .palette(capped)
            }
        default: self = .bw
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .bw: try container.encode("bw", forKey: .type)
        case .twoTone(let fg, let bg):
            try container.encode("twoTone", forKey: .type)
            try container.encode(fg, forKey: .foreground)
            try container.encode(bg, forKey: .background)
        case .dominantTwoTone(let flipped, let sat, let light):
            try container.encode("dominantTwoTone", forKey: .type)
            if flipped { try container.encode(true, forKey: .flipped) }
            if sat != 0 { try container.encode(sat, forKey: .saturationShift) }
            if light != 0 { try container.encode(light, forKey: .lightnessShift) }
        case .color(let levels):
            try container.encode("color", forKey: .type)
            try container.encode(levels, forKey: .levels)
        case .palette(let colors):
            try container.encode("palette", forKey: .type)
            try container.encode(colors, forKey: .palette)
        }
    }
}

/// Canonical retro / vintage palettes for `DitherColorMode.palette`. UI can
/// surface these as named presets so users don't have to enter colours by hand.
/// Sources cited inline.
public enum VintagePalette {
    /// Original Game Boy DMG-01 LCD greens, as documented in the Pan Docs.
    /// Source: <https://gbdev.io/pandocs/Color.html>.
    public static let gameBoy: [CodableColor] = [
        CodableColor(unchecked: "#0F380F"),
        CodableColor(unchecked: "#306230"),
        CodableColor(unchecked: "#8BAC0F"),
        CodableColor(unchecked: "#9BBC0F"),
    ]

    /// NES system palette — the 4 most-used colours from the standard NTSC
    /// palette. Source: <https://www.nesdev.org/wiki/PPU_palettes>.
    public static let nes: [CodableColor] = [
        CodableColor(unchecked: "#000000"),
        CodableColor(unchecked: "#7C7C7C"),
        CodableColor(unchecked: "#FCFCFC"),
        CodableColor(unchecked: "#A4E4FC"),
    ]

    /// Commodore 64 16-colour palette (Pepto's calibration).
    /// Source: <https://www.pepto.de/projects/colorvic/>.
    public static let c64: [CodableColor] = [
        CodableColor(unchecked: "#000000"), CodableColor(unchecked: "#FFFFFF"),
        CodableColor(unchecked: "#883932"), CodableColor(unchecked: "#67B6BD"),
        CodableColor(unchecked: "#8B3F96"), CodableColor(unchecked: "#55A049"),
        CodableColor(unchecked: "#40318D"), CodableColor(unchecked: "#BFCE72"),
        CodableColor(unchecked: "#8B5429"), CodableColor(unchecked: "#574200"),
        CodableColor(unchecked: "#B86962"), CodableColor(unchecked: "#505050"),
        CodableColor(unchecked: "#787878"), CodableColor(unchecked: "#94E089"),
        CodableColor(unchecked: "#7869C4"), CodableColor(unchecked: "#9F9F9F"),
    ]

    /// IBM CGA palette 1 high-intensity (the cyan/magenta/white colour set
    /// every 1980s game seemed to use). Source: IBM 6322508 Color Graphics
    /// Adapter manual.
    public static let cga: [CodableColor] = [
        CodableColor(unchecked: "#000000"),
        CodableColor(unchecked: "#55FFFF"),
        CodableColor(unchecked: "#FF55FF"),
        CodableColor(unchecked: "#FFFFFF"),
    ]

    /// PICO-8 fantasy console — the full fixed 16-colour palette.
    /// Source: <https://pico-8.fandom.com/wiki/Palette>.
    public static let pico8: [CodableColor] = [
        CodableColor(unchecked: "#000000"), CodableColor(unchecked: "#1D2B53"),
        CodableColor(unchecked: "#7E2553"), CodableColor(unchecked: "#008751"),
        CodableColor(unchecked: "#AB5236"), CodableColor(unchecked: "#5F574F"),
        CodableColor(unchecked: "#C2C3C7"), CodableColor(unchecked: "#FFF1E8"),
        CodableColor(unchecked: "#FF004D"), CodableColor(unchecked: "#FFA300"),
        CodableColor(unchecked: "#FFEC27"), CodableColor(unchecked: "#00E436"),
        CodableColor(unchecked: "#29ADFF"), CodableColor(unchecked: "#83769C"),
        CodableColor(unchecked: "#FF77A8"), CodableColor(unchecked: "#FFCCAA"),
    ]

    /// ZX Spectrum — 8 basic colours at normal (0xD7) and bright (0xFF)
    /// levels; black has no bright variant, so 15 unique entries.
    /// Source: <https://en.wikipedia.org/wiki/ZX_Spectrum_graphic_modes>.
    public static let zxSpectrum: [CodableColor] = [
        CodableColor(unchecked: "#000000"),
        CodableColor(unchecked: "#0000D7"), CodableColor(unchecked: "#D70000"),
        CodableColor(unchecked: "#D700D7"), CodableColor(unchecked: "#00D700"),
        CodableColor(unchecked: "#00D7D7"), CodableColor(unchecked: "#D7D700"),
        CodableColor(unchecked: "#D7D7D7"),
        CodableColor(unchecked: "#0000FF"), CodableColor(unchecked: "#FF0000"),
        CodableColor(unchecked: "#FF00FF"), CodableColor(unchecked: "#00FF00"),
        CodableColor(unchecked: "#00FFFF"), CodableColor(unchecked: "#FFFF00"),
        CodableColor(unchecked: "#FFFFFF"),
    ]

    /// IBM EGA — the canonical 16-colour default palette (6-bit RGB,
    /// 0x55/0xAA component levels). Source: IBM Enhanced Graphics Adapter
    /// manual.
    public static let ega: [CodableColor] = [
        CodableColor(unchecked: "#000000"), CodableColor(unchecked: "#0000AA"),
        CodableColor(unchecked: "#00AA00"), CodableColor(unchecked: "#00AAAA"),
        CodableColor(unchecked: "#AA0000"), CodableColor(unchecked: "#AA00AA"),
        CodableColor(unchecked: "#AA5500"), CodableColor(unchecked: "#AAAAAA"),
        CodableColor(unchecked: "#555555"), CodableColor(unchecked: "#5555FF"),
        CodableColor(unchecked: "#55FF55"), CodableColor(unchecked: "#55FFFF"),
        CodableColor(unchecked: "#FF5555"), CodableColor(unchecked: "#FF55FF"),
        CodableColor(unchecked: "#FFFF55"), CodableColor(unchecked: "#FFFFFF"),
    ]

    /// Original Macintosh 1-bit black & white.
    public static let mac1Bit: [CodableColor] = [
        CodableColor(unchecked: "#000000"),
        CodableColor(unchecked: "#FFFFFF"),
    ]

    /// UI-facing preset selector. Not persisted directly — the UI translates
    /// presets to / from `DitherColorMode.palette([CodableColor])` by
    /// comparing colour arrays: if the stored palette matches one of the
    /// presets exactly, the picker selects that preset; otherwise it falls
    /// back to `.custom` and lets the user edit individual swatches.
    public enum Preset: String, CaseIterable, Hashable, Sendable {
        case gameBoy    = "Game Boy"
        case nes        = "NES"
        case c64        = "C64"
        case cga        = "CGA"
        case pico8      = "PICO-8"
        case zxSpectrum = "ZX Spectrum"
        case ega        = "EGA"
        case mac1Bit    = "Mac 1-bit"
        case custom     = "Custom"

        /// Concrete palette for the preset. `.custom` returns an empty list
        /// — callers preserve the user's current colours when switching TO
        /// custom rather than overwriting them.
        public var colors: [CodableColor] {
            switch self {
            case .gameBoy:    return VintagePalette.gameBoy
            case .nes:        return VintagePalette.nes
            case .c64:        return VintagePalette.c64
            case .cga:        return VintagePalette.cga
            case .pico8:      return VintagePalette.pico8
            case .zxSpectrum: return VintagePalette.zxSpectrum
            case .ega:        return VintagePalette.ega
            case .mac1Bit:    return VintagePalette.mac1Bit
            case .custom:     return []
            }
        }

        /// Identify which preset (if any) a stored palette matches. Used to
        /// drive the UI picker so loading a preset round-trips cleanly. Any
        /// user edit that diverges from all presets flips the picker to
        /// `.custom` automatically.
        public static func matching(_ palette: [CodableColor]) -> Preset {
            for preset in Preset.allCases where preset != .custom {
                if preset.colors == palette { return preset }
            }
            return .custom
        }
    }
}

public struct DitherLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var algorithm: DitherAlgorithm
    public var colorMode: DitherColorMode
    public var bayerLevel: Int
    public var pixelScale: Int
    /// Controls the black/white decision point (0.1–0.9, default 0.5).
    /// Lower = darker output (more black), higher = brighter output (more white).
    public var threshold: Double
    /// Pre-sharpen amount before dithering (0–1, default 0 = off).
    /// Enhances edge detail that would otherwise be lost during quantization.
    public var sharpen: Double
    /// Contrast boost before dithering (0–1, default 0 = no change).
    /// Applies an S-curve to expand tonal range before quantization.
    public var contrast: Double
    /// Layer-stack opacity for the final compose. 0 = no layer contribution,
    /// 1 = fully applied. Consumed by `LayerCompositor.compose`. Defaults
    /// to 1 so existing presets without this field behave identically.
    public var opacity: Double
    /// Blend mode used by `LayerCompositor.compose` when layering the
    /// dithered output onto the current pipeline buffer. `.normal`
    /// preserves the pre-blend-modes behaviour.
    public var blendMode: LayerBlendMode

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        algorithm: DitherAlgorithm = .atkinson,
        colorMode: DitherColorMode = .bw,
        bayerLevel: Int = 2,
        pixelScale: Int = 1,
        threshold: Double = 0.5,
        sharpen: Double = 0,
        contrast: Double = 0,
        opacity: Double = 1.0,
        blendMode: LayerBlendMode = .normal
    ) {
        self.id = id
        self.enabled = enabled
        self.algorithm = algorithm
        self.colorMode = colorMode
        self.bayerLevel = max(1, min(4, bayerLevel))
        self.pixelScale = max(1, min(8, pixelScale))
        self.threshold = max(0.1, min(0.9, threshold))
        self.sharpen = max(0, min(1, sharpen))
        self.contrast = max(0, min(1, contrast))
        self.opacity = max(0, min(1, opacity))
        self.blendMode = blendMode
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, algorithm, colorMode, bayerLevel, pixelScale, threshold, sharpen, contrast
        case opacity, blendMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            algorithm: try container.decode(DitherAlgorithm.self, forKey: .algorithm),
            colorMode: try container.decode(DitherColorMode.self, forKey: .colorMode),
            bayerLevel: try container.decode(Int.self, forKey: .bayerLevel),
            pixelScale: try container.decode(Int.self, forKey: .pixelScale),
            threshold: try container.decodeIfPresent(Double.self, forKey: .threshold) ?? 0.5,
            sharpen: try container.decodeIfPresent(Double.self, forKey: .sharpen) ?? 0,
            contrast: try container.decodeIfPresent(Double.self, forKey: .contrast) ?? 0,
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0,
            blendMode: try container.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .normal
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(algorithm, forKey: .algorithm)
        try c.encode(colorMode, forKey: .colorMode)
        try c.encode(bayerLevel, forKey: .bayerLevel)
        try c.encode(pixelScale, forKey: .pixelScale)
        try c.encode(threshold, forKey: .threshold)
        try c.encode(sharpen, forKey: .sharpen)
        try c.encode(contrast, forKey: .contrast)
        // Skip defaults so existing-style YAML stays clean.
        if opacity != 1.0 { try c.encode(opacity, forKey: .opacity) }
        if blendMode != .normal { try c.encode(blendMode, forKey: .blendMode) }
    }
}

// MARK: - Aspect Ratio

public struct AspectRatioLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var ratioWidth: Int
    public var ratioHeight: Int
    public var isCustomRatio: Bool
    public var offsetX: Double  // -1.0 (left) to 1.0 (right), 0 = center
    public var offsetY: Double  // -1.0 (bottom) to 1.0 (top), 0 = center

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        ratioWidth: Int = 1,
        ratioHeight: Int = 1,
        isCustomRatio: Bool = false,
        offsetX: Double = 0,
        offsetY: Double = 0
    ) {
        self.id = id
        self.enabled = enabled
        self.ratioWidth = max(1, ratioWidth)
        self.ratioHeight = max(1, ratioHeight)
        self.isCustomRatio = isCustomRatio
        self.offsetX = max(-1, min(1, offsetX))
        self.offsetY = max(-1, min(1, offsetY))
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, ratioWidth, ratioHeight, isCustomRatio, offsetX, offsetY
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            ratioWidth: try container.decode(Int.self, forKey: .ratioWidth),
            ratioHeight: try container.decode(Int.self, forKey: .ratioHeight),
            isCustomRatio: try container.decodeIfPresent(Bool.self, forKey: .isCustomRatio) ?? false,
            offsetX: try container.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0,
            offsetY: try container.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        )
    }

    /// Compute the crop rect for a given image size.
    public func cropRect(for imageSize: CGSize) -> CGRect {
        let targetRatio = CGFloat(ratioWidth) / CGFloat(ratioHeight)
        let imageRatio = imageSize.width / imageSize.height

        let cropW: CGFloat
        let cropH: CGFloat

        if targetRatio > imageRatio {
            cropW = imageSize.width
            cropH = imageSize.width / targetRatio
        } else {
            cropW = imageSize.height * targetRatio
            cropH = imageSize.height
        }

        let maxOffsetX = (imageSize.width - cropW) / 2
        let maxOffsetY = (imageSize.height - cropH) / 2

        let cropX = maxOffsetX + offsetX * maxOffsetX
        let cropY = maxOffsetY + offsetY * maxOffsetY

        return CGRect(
            x: cropX.rounded(.down),
            y: cropY.rounded(.down),
            width: cropW.rounded(.down),
            height: cropH.rounded(.down)
        )
    }

    /// Compute output size after cropping.
    public func croppedSize(for imageSize: CGSize) -> CGSize {
        let rect = cropRect(for: imageSize)
        return CGSize(width: rect.width, height: rect.height)
    }
}

// MARK: - LUT

public struct LUTLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var lutName: String
    public var lutFileName: String
    /// Per-effect "fill": how much of the LUT-transformed colour to keep
    /// vs. the straight source. `LUTRenderer.apply` consumes this as a
    /// lerp factor before the layer-level compose step.
    public var intensity: Double
    /// Layer-stack opacity consumed by `LayerCompositor.compose` when
    /// laying the LUT-applied image over the current pipeline buffer.
    /// Orthogonal to `intensity` (which controls internal mix). Default
    /// 1.0 preserves pre-blend-modes behaviour.
    public var opacity: Double
    /// Blend mode used by the final compose. `.normal` at opacity 1.0
    /// matches the pre-blend-modes pipeline exactly.
    public var blendMode: LayerBlendMode

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        lutName: String = "",
        lutFileName: String = "",
        intensity: Double = 1.0,
        opacity: Double = 1.0,
        blendMode: LayerBlendMode = .normal
    ) {
        self.id = id
        self.enabled = enabled
        self.lutName = lutName
        self.lutFileName = lutFileName
        self.intensity = max(0, min(1, intensity))
        self.opacity = max(0, min(1, opacity))
        self.blendMode = blendMode
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, lutName, lutFileName, intensity, opacity, blendMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            lutName: try container.decodeIfPresent(String.self, forKey: .lutName) ?? "",
            lutFileName: try container.decodeIfPresent(String.self, forKey: .lutFileName) ?? "",
            intensity: try container.decodeIfPresent(Double.self, forKey: .intensity) ?? 1.0,
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0,
            blendMode: try container.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .normal
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(lutName, forKey: .lutName)
        try c.encode(lutFileName, forKey: .lutFileName)
        try c.encode(intensity, forKey: .intensity)
        if opacity != 1.0 { try c.encode(opacity, forKey: .opacity) }
        if blendMode != .normal { try c.encode(blendMode, forKey: .blendMode) }
    }
}

// MARK: - Shader

public enum ShaderStyle: String, Codable, CaseIterable, Sendable {
    case ascii
    case crimewave
    case narc
    case shiba
    case pixelSort
    case distantPast
    case crt
    case halftone
    case kuwahara
    case roughBorder
    case filmGrain
    case bwFilm

    public var label: String {
        switch self {
        case .ascii: return "ASCII"
        case .crimewave: return "Crimewave"
        case .narc: return "Narc"
        case .shiba: return "Shiba"
        case .pixelSort: return "Pixel Sort"
        case .distantPast: return "Distant Past"
        case .crt: return "CRT"
        case .halftone: return "Halftone"
        case .kuwahara: return "Kuwahara"
        case .roughBorder: return "Rough Border"
        case .filmGrain: return "Film Grain"
        case .bwFilm: return "B&W Film"
        }
    }

    /// SF Symbol name for the "+ Add Layer" menu entry. Mirrors the per-
    /// variant `GPUEffectKind.menuIcon` pattern so each shader surfaces as
    /// its own first-class filter in the add-layer picker rather than being
    /// hidden under an umbrella "+ Shader" button.
    public var menuIcon: String {
        switch self {
        case .ascii:       return "terminal"
        case .crimewave:   return "flame"
        case .narc:        return "moon.stars"
        case .shiba:       return "pawprint"
        case .pixelSort:   return "rectangle.split.3x1"
        case .distantPast: return "hourglass"
        case .crt:         return "tv"
        case .halftone:    return "circle.grid.hex"
        case .kuwahara:    return "paintbrush.pointed"
        case .roughBorder: return "square.dashed.inset.filled"
        case .filmGrain:   return "film"
        case .bwFilm:      return "circle.lefthalf.filled.inverse"
        }
    }

    /// Constructs a `.shader` CompositionLayer pre-scoped to this style
    /// with default parameters. Used by the add-layer menu so clicking
    /// "+ ASCII" lands the user on a ready-to-tune ASCII layer.
    public func makeDefaultLayer() -> CompositionLayer {
        .shader(ShaderLayerParams(style: self))
    }
}

public enum ASCIIColorMode: Codable, Equatable, Sendable {
    case manual(foreground: CodableColor, background: CodableColor)
    case dominantTwoTone(flipped: Bool = false, saturationShift: Double = 0, lightnessShift: Double = 0)
    case source(background: CodableColor = .black)
    case gradient(color1: CodableColor, color2: CodableColor, background: CodableColor = .black)

    private enum CodingKeys: String, CodingKey {
        case type, foreground, background, flipped, saturationShift, lightnessShift
        case color1, color2
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decodeIfPresent(String.self, forKey: .type) ?? "manual"
        switch type {
        case "manual":
            self = .manual(
                foreground: try container.decodeIfPresent(CodableColor.self, forKey: .foreground) ?? .white,
                background: try container.decodeIfPresent(CodableColor.self, forKey: .background) ?? .black
            )
        case "dominantTwoTone":
            self = .dominantTwoTone(
                flipped: try container.decodeIfPresent(Bool.self, forKey: .flipped) ?? false,
                saturationShift: try container.decodeIfPresent(Double.self, forKey: .saturationShift) ?? 0,
                lightnessShift: try container.decodeIfPresent(Double.self, forKey: .lightnessShift) ?? 0
            )
        case "source":
            self = .source(
                background: try container.decodeIfPresent(CodableColor.self, forKey: .background) ?? .black
            )
        case "gradient":
            self = .gradient(
                color1: try container.decodeIfPresent(CodableColor.self, forKey: .color1) ?? .black,
                color2: try container.decodeIfPresent(CodableColor.self, forKey: .color2) ?? .white,
                background: try container.decodeIfPresent(CodableColor.self, forKey: .background) ?? .black
            )
        default:
            self = .manual(foreground: .white, background: .black)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .manual(let foreground, let background):
            try container.encode("manual", forKey: .type)
            try container.encode(foreground, forKey: .foreground)
            try container.encode(background, forKey: .background)
        case .dominantTwoTone(let flipped, let saturationShift, let lightnessShift):
            try container.encode("dominantTwoTone", forKey: .type)
            if flipped { try container.encode(true, forKey: .flipped) }
            if saturationShift != 0 { try container.encode(saturationShift, forKey: .saturationShift) }
            if lightnessShift != 0 { try container.encode(lightnessShift, forKey: .lightnessShift) }
        case .source(let background):
            try container.encode("source", forKey: .type)
            try container.encode(background, forKey: .background)
        case .gradient(let color1, let color2, let background):
            try container.encode("gradient", forKey: .type)
            try container.encode(color1, forKey: .color1)
            try container.encode(color2, forKey: .color2)
            try container.encode(background, forKey: .background)
        }
    }
}

public struct ASCIIShaderParams: Codable, Equatable, Sendable {
    public var cellSize: Int
    public var edgeBias: Double
    public var colorMode: ASCIIColorMode
    public var invert: Bool
    public var exposure: Double
    public var attenuation: Double
    public var blackLevel: Double
    /// Custom character palette, ordered dim → bright. `nil` uses the baked
    /// `fillASCII.png` / `edgesASCII.png` atlases. Non-nil triggers runtime
    /// atlas generation via `ASCIIAtlasGenerator`.
    public var characters: String?
    /// PostScript font name for runtime glyph rasterisation. `nil` picks
    /// Menlo. Any installed system font name is accepted.
    public var fontName: String?
    /// Orthogonal to `characters` / `fontName`. Controls the atlas cell
    /// size independently:
    ///   - false (default): 8×8 atlas. Pure-default case (no chars, no
    ///     font, no hi-res) reads the baked `fillASCII.png` pixel-art PNG;
    ///     anything customised rasterises through Core Text at 8×8.
    ///   - true: 16×16 atlas, always Core Text. Sharper serif / antialias
    ///     edge at 4× the atlas bytes.
    ///
    /// The toggle was previously coupled to "whether we rasterise at all",
    /// which made flipping it also swap the glyph *source* (baked PNG →
    /// Core Text). That was the UX trap the user flagged. Now the toggle
    /// only controls resolution; glyph source changes only with
    /// characters/font edits.
    public var highDetail: Bool

    public init(
        cellSize: Int = 10,
        edgeBias: Double = 0.5,
        colorMode: ASCIIColorMode? = nil,
        foreground: CodableColor = .white,
        background: CodableColor = .black,
        invert: Bool = false,
        exposure: Double = 1.0,
        attenuation: Double = 1.0,
        blackLevel: Double = 0.0,
        characters: String? = nil,
        fontName: String? = nil,
        highDetail: Bool = false
    ) {
        self.cellSize = cellSize
        self.edgeBias = edgeBias
        self.colorMode = colorMode ?? .manual(foreground: foreground, background: background)
        self.invert = invert
        self.exposure = exposure
        self.attenuation = attenuation
        self.blackLevel = blackLevel
        self.characters = characters
        self.fontName = fontName
        self.highDetail = highDetail
    }

    private enum CodingKeys: String, CodingKey {
        case cellSize, edgeBias, colorMode, foreground, background, invert
        case exposure, attenuation, blackLevel, characters, fontName, highDetail
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedColorMode: ASCIIColorMode
        if let explicitMode = try container.decodeIfPresent(ASCIIColorMode.self, forKey: .colorMode) {
            decodedColorMode = explicitMode
        } else {
            decodedColorMode = .manual(
                foreground: try container.decodeIfPresent(CodableColor.self, forKey: .foreground) ?? .white,
                background: try container.decodeIfPresent(CodableColor.self, forKey: .background) ?? .black
            )
        }

        self.init(
            cellSize: try container.decodeIfPresent(Int.self, forKey: .cellSize) ?? 10,
            edgeBias: try container.decodeIfPresent(Double.self, forKey: .edgeBias) ?? 0.5,
            colorMode: decodedColorMode,
            invert: try container.decodeIfPresent(Bool.self, forKey: .invert) ?? false,
            exposure: try container.decodeIfPresent(Double.self, forKey: .exposure) ?? 1.0,
            attenuation: try container.decodeIfPresent(Double.self, forKey: .attenuation) ?? 1.0,
            blackLevel: try container.decodeIfPresent(Double.self, forKey: .blackLevel) ?? 0.0,
            characters: try container.decodeIfPresent(String.self, forKey: .characters),
            fontName: try container.decodeIfPresent(String.self, forKey: .fontName),
            highDetail: try container.decodeIfPresent(Bool.self, forKey: .highDetail) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(cellSize, forKey: .cellSize)
        try container.encode(edgeBias, forKey: .edgeBias)
        try container.encode(colorMode, forKey: .colorMode)
        try container.encode(invert, forKey: .invert)
        if exposure != 1.0 { try container.encode(exposure, forKey: .exposure) }
        if attenuation != 1.0 { try container.encode(attenuation, forKey: .attenuation) }
        if blackLevel != 0.0 { try container.encode(blackLevel, forKey: .blackLevel) }
        if let characters, !characters.isEmpty {
            try container.encode(characters, forKey: .characters)
        }
        if let fontName, !fontName.isEmpty {
            try container.encode(fontName, forKey: .fontName)
        }
        if highDetail { try container.encode(highDetail, forKey: .highDetail) }
    }
}

public struct CrimewaveShaderParams: Codable, Equatable, Sendable {
    public var neon: Double
    public var softness: Double
    public var contrast: Double
    public var grain: Double

    public init(
        neon: Double = 0.7,
        softness: Double = 0.4,
        contrast: Double = 1.15,
        grain: Double = 0.2
    ) {
        self.neon = neon
        self.softness = softness
        self.contrast = contrast
        self.grain = grain
    }
}

public struct NarcShaderParams: Codable, Equatable, Sendable {
    public var contrast: Double
    public var crush: Double
    public var temperature: Double
    public var grain: Double

    public init(
        contrast: Double = 1.25,
        crush: Double = 0.35,
        temperature: Double = -0.1,
        grain: Double = 0.25
    ) {
        self.contrast = contrast
        self.crush = crush
        self.temperature = temperature
        self.grain = grain
    }
}

public struct ShibaShaderParams: Codable, Equatable, Sendable {
    public var warmth: Double
    public var softness: Double
    public var saturation: Double
    public var grain: Double

    public init(
        warmth: Double = 0.2,
        softness: Double = 0.3,
        saturation: Double = 0.15,
        grain: Double = 0.1
    ) {
        self.warmth = warmth
        self.softness = softness
        self.saturation = saturation
        self.grain = grain
    }
}

public enum PixelSortDirection: String, Codable, Equatable, Sendable, CaseIterable {
    case horizontal
    case vertical
    /// Anti-diagonal sweep — `dir = normalize(1, 1)` along lines of constant
    /// `floor(pixel.x - pixel.y)`. Lifted directly from Kim Asendorf's
    /// original 2010 Processing sketch.
    case diagonal
}

/// Span-detection criterion. Determines which pixels belong to a single
/// sort-able run. The classic Framer behaviour is `.luminance`, retained as
/// the default. The other four options are Kim Asendorf's original modes
/// (Black / White / Bright / Dark) — see grainrad/notes/pixel-sort.md.
public enum PixelSortSpanMode: String, Codable, Equatable, Sendable, CaseIterable {
    /// Default Framer behaviour: span continues while `luminance >= threshold`.
    /// Existing presets that don't carry a `spanMode` field decode to this
    /// case so legacy behaviour is preserved.
    case luminance
    /// Kim Asendorf "Black": span starts when `luminance > threshold * 0.25`,
    /// ends when it drops below — sorts emerge from shadow regions.
    case kimBlack
    /// Kim Asendorf "White": span starts when `luminance < 1 - threshold * 0.25`,
    /// ends when it rises above — sorts emerge from highlights.
    case kimWhite
    /// Kim Asendorf "Bright": span uses `max(r,g,b) > threshold`. Stays in
    /// well-lit, saturated regions.
    case kimBright
    /// Kim Asendorf "Dark": span uses `max(r,g,b) < threshold`. Stays in
    /// shadow / desaturated regions.
    case kimDark
}

/// What value each pixel is ranked by when sorting inside a span. Orthogonal
/// to `PixelSortSpanMode` (which decides what counts as a span): span mode
/// picks the *region*, sort criterion picks the *ordering*. Reusing the
/// existing `PixelSortMode` enum from the `.gpuEffect.glitch.pixelSort`
/// bucket — same semantics (brightness = max(r,g,b), luminance = Rec.601,
/// hue = HSV angle), just now reachable from the `.shader.pixelSort` path
/// too.
public typealias PixelSortCriterion = PixelSortMode

public struct PixelSortShaderParams: Codable, Equatable, Sendable {
    public var threshold: Double
    public var direction: PixelSortDirection
    public var span: Int
    public var amount: Double
    /// Span detection criterion. Defaults to `.luminance` so existing presets
    /// behave identically to before this knob existed.
    public var spanMode: PixelSortSpanMode
    /// Sort criterion — what value each pixel contributes to the ordering
    /// inside a span. Orthogonal to `spanMode`. Default `.luminance` keeps
    /// the classic behaviour (sort streaks by perceived intensity).
    public var sortBy: PixelSortCriterion
    /// Per-line threshold jitter (0 = uniform, 1 = ±25% per row/column/diagonal).
    /// Each line gets a deterministic hash of its `lineCoord` modulating the
    /// effective threshold — adjacent lines get different span lengths,
    /// breaking up the mechanical look. Stable frame-to-frame for stills.
    public var randomness: Double
    /// Sort descending by the chosen criterion instead of ascending.
    public var reverse: Bool

    public init(
        threshold: Double = 0.65,
        direction: PixelSortDirection = .horizontal,
        span: Int = 24,
        amount: Double = 1.0,
        spanMode: PixelSortSpanMode = .luminance,
        sortBy: PixelSortCriterion = .luminance,
        randomness: Double = 0.0,
        reverse: Bool = false
    ) {
        self.threshold = threshold
        self.direction = direction
        self.span = span
        self.amount = amount
        self.spanMode = spanMode
        self.sortBy = sortBy
        self.randomness = randomness
        self.reverse = reverse
    }

    private enum CodingKeys: String, CodingKey {
        case threshold, direction, span, amount, spanMode, sortBy, randomness, reverse
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // All new fields decode optionally with sensible defaults so old YAML
        // and presets continue to load and behave identically.
        self.init(
            threshold: try container.decodeIfPresent(Double.self, forKey: .threshold) ?? 0.65,
            direction: try container.decodeIfPresent(PixelSortDirection.self, forKey: .direction) ?? .horizontal,
            span: try container.decodeIfPresent(Int.self, forKey: .span) ?? 24,
            amount: try container.decodeIfPresent(Double.self, forKey: .amount) ?? 1.0,
            spanMode: try container.decodeIfPresent(PixelSortSpanMode.self, forKey: .spanMode) ?? .luminance,
            sortBy: try container.decodeIfPresent(PixelSortCriterion.self, forKey: .sortBy) ?? .luminance,
            randomness: try container.decodeIfPresent(Double.self, forKey: .randomness) ?? 0.0,
            reverse: try container.decodeIfPresent(Bool.self, forKey: .reverse) ?? false
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(threshold, forKey: .threshold)
        try container.encode(direction, forKey: .direction)
        try container.encode(span, forKey: .span)
        try container.encode(amount, forKey: .amount)
        // Skip emitting defaults so existing-style YAML stays clean.
        if spanMode != .luminance { try container.encode(spanMode, forKey: .spanMode) }
        if sortBy != .luminance { try container.encode(sortBy, forKey: .sortBy) }
        if randomness != 0 { try container.encode(randomness, forKey: .randomness) }
        if reverse { try container.encode(reverse, forKey: .reverse) }
    }
}

public struct DistantPastShaderParams: Codable, Equatable, Sendable {
    public var paletteDepth: Int
    public var fade: Double
    public var softness: Double
    public var grain: Double

    public init(
        paletteDepth: Int = 6,
        fade: Double = 0.3,
        softness: Double = 0.2,
        grain: Double = 0.15
    ) {
        self.paletteDepth = paletteDepth
        self.fade = fade
        self.softness = softness
        self.grain = grain
    }
}

public struct CRTShaderParams: Codable, Equatable, Sendable {
    public var curvature: Double
    public var lineSize: Int
    public var lineStrength: Double
    public var brightness: Double
    public var vignette: Double

    public init(
        curvature: Double = 6.0,
        lineSize: Int = 1,
        lineStrength: Double = 1.0,
        brightness: Double = 0.0,
        vignette: Double = 30.0
    ) {
        self.curvature = curvature
        self.lineSize = lineSize
        self.lineStrength = lineStrength
        self.brightness = brightness
        self.vignette = vignette
    }
}

public struct HalftoneShaderParams: Codable, Equatable, Sendable {
    public var dotSize: Double
    public var contrast: Double
    public var monochrome: Bool

    public init(
        dotSize: Double = 1.0,
        contrast: Double = 1.0,
        monochrome: Bool = false
    ) {
        self.dotSize = dotSize
        self.contrast = contrast
        self.monochrome = monochrome
    }
}

public struct KuwaharaShaderParams: Codable, Equatable, Sendable {
    public var kernelSize: Int
    /// How much of the Kuwahara-filtered colour to keep. 1.0 = full effect
    /// (default), 0.0 = pass-through to the source. Internally the shader
    /// computes `mix(srcOrig, bestColor, softness)`.
    ///
    /// Replaces a legacy `sharpness` field that ran 0..8 with inverted
    /// semantics (`bestColor + (srcOrig - bestColor) * (sharpness / 8.0)`,
    /// where higher meant *less* effect). Decoding accepts either field —
    /// legacy `sharpness` is mapped via `softness = 1 - sharpness/8`.
    public var softness: Double

    public init(
        kernelSize: Int = 4,
        softness: Double = 1.0
    ) {
        self.kernelSize = kernelSize
        self.softness = softness
    }

    private enum CodingKeys: String, CodingKey {
        case kernelSize
        case softness
        case sharpness  // legacy — read-only
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.kernelSize = try c.decodeIfPresent(Int.self, forKey: .kernelSize) ?? 4
        if let s = try c.decodeIfPresent(Double.self, forKey: .softness) {
            self.softness = s
        } else if let legacy = try c.decodeIfPresent(Double.self, forKey: .sharpness) {
            // Legacy: sharpness 0..8 (0 = full effect, 8 = pass-through).
            self.softness = max(0.0, min(1.0, 1.0 - legacy / 8.0))
        } else {
            self.softness = 1.0
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kernelSize, forKey: .kernelSize)
        try c.encode(softness, forKey: .softness)
    }
}

/// The 14 edge characters of the rough border, mirroring Silver Efex Pro 3's
/// Image Borders Type 1–14 picker. All are procedural recipes over the same
/// seeded noise field (RoughBorder.metal `roughBorderFragment` switch) — the
/// numbering is SEP3's; each case's raw value is what presets store, so
/// cases must never be renamed or removed (house rule 4).
public enum RoughBorderType: String, Codable, CaseIterable, Sendable {
    case type1, type2, type3, type4, type5, type6, type7
    case type8, type9, type10, type11, type12, type13, type14

    public var label: String {
        switch self {
        case .type1:  return "Type 1 · Clean Line"
        case .type2:  return "Type 2 · Double Rebate"
        case .type3:  return "Type 3 · Torn"
        case .type4:  return "Type 4 · Fine Ragged"
        case .type5:  return "Type 5 · Brushed"
        case .type6:  return "Type 6 · Heavy Torn"
        case .type7:  return "Type 7 · Jagged"
        case .type8:  return "Type 8 · Dashed"
        case .type9:  return "Type 9 · Soft Fade"
        case .type10: return "Type 10 · Torn + Line"
        case .type11: return "Type 11 · Spatter"
        case .type12: return "Type 12 · Wavy"
        case .type13: return "Type 13 · Turbulent"
        case .type14: return "Type 14 · Grunge Band"
        }
    }

    /// Uniform payload value consumed by the shader's recipe switch.
    public var shaderIndex: Int {
        switch self {
        case .type1: return 1;  case .type2: return 2;  case .type3: return 3
        case .type4: return 4;  case .type5: return 5;  case .type6: return 6
        case .type7: return 7;  case .type8: return 8;  case .type9: return 9
        case .type10: return 10; case .type11: return 11; case .type12: return 12
        case .type13: return 13; case .type14: return 14
        }
    }
}

/// Seeded procedural darkroom border (RoughBorder.metal). Behavior modeled
/// on Silver Efex Pro 3's Image Borders: thickness and noise are computed
/// in units of min(width, height), so the border stays proportional across
/// resolutions and aspect ratios, and `seed` makes each variation exactly
/// reproducible (SEP3's "Vary Border" number).
public struct RoughBorderShaderParams: Codable, Equatable, Sendable {
    /// Which of the 14 edge characters to render.
    public var borderType: RoughBorderType
    /// Border thickness as a fraction of min(width, height). 0..0.25.
    public var size: Double
    /// How far the boundary wanders, as a fraction of `size`. 0..1.
    public var spread: Double
    /// Clean (long smooth undulation) .. rough (dense jagged grain). 0..1.
    public var roughness: Double
    /// Vary-border seed — same seed reproduces the identical border.
    public var seed: Int
    /// When true, each image derives its own seed from a stable hash of the
    /// source filename (combined with `seed`): every image in a batch gets a
    /// different border, but re-rendering the same image — preview, export,
    /// or a re-run — always reproduces the identical edge.
    public var varyPerImage: Bool
    public var borderColor: CodableColor

    public init(
        borderType: RoughBorderType = .type3,
        size: Double = 0.01,
        spread: Double = 0.5,
        roughness: Double = 0.5,
        seed: Int = 1,
        varyPerImage: Bool = false,
        borderColor: CodableColor = .black
    ) {
        self.borderType = borderType
        self.size = max(0, min(0.25, size))
        self.spread = max(0, min(1, spread))
        self.roughness = max(0, min(1, roughness))
        self.seed = seed
        self.varyPerImage = varyPerImage
        self.borderColor = borderColor
    }

    private enum CodingKeys: String, CodingKey {
        case borderType, size, spread, roughness, seed, varyPerImage, borderColor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            // .type3 (torn) was the only recipe before the Type picker
            // existed — layers saved then keep their look. Raw-string decode
            // so an unknown FUTURE type falls back instead of throwing —
            // a throwing decode would hide the preset from the library.
            borderType: (try c.decodeIfPresent(String.self, forKey: .borderType))
                .flatMap(RoughBorderType.init(rawValue:)) ?? .type3,
            size: try c.decodeIfPresent(Double.self, forKey: .size) ?? 0.01,
            spread: try c.decodeIfPresent(Double.self, forKey: .spread) ?? 0.5,
            roughness: try c.decodeIfPresent(Double.self, forKey: .roughness) ?? 0.5,
            seed: try c.decodeIfPresent(Int.self, forKey: .seed) ?? 1,
            varyPerImage: try c.decodeIfPresent(Bool.self, forKey: .varyPerImage) ?? false,
            borderColor: try c.decodeIfPresent(CodableColor.self, forKey: .borderColor) ?? .black
        )
    }
}

/// Film stocks for the Film Grain effect — the Silver Efex Pro 2 film-type
/// roster (SEP3 renamed these to fictional names; we keep the real ones).
/// Each stock is a grain profile: a grains-per-pixel density and a soft↔hard
/// character, applied when the user picks the stock. Raw values are stored
/// in presets — never rename or remove cases (house rule 4).
public enum FilmGrainStock: String, Codable, CaseIterable, Sendable {
    case custom
    case agfaAPX100, agfaAPX400
    case fujiAcros100, fujiNeopan1600
    case ilfordPanF50, ilfordFP4, ilfordDelta100, ilfordDelta400
    case ilfordHP5, ilfordXP2, ilfordDelta3200
    case kodakTMax100, kodakTMax400, kodakBW400CN, kodakTriX400, kodakP3200
    case rolleiOrtho25, rolleiRetro80s, rolleiRetro100, rolleiIR400
    // Films present in SEP3's own picker (grain measured 2026-07-19) that
    // were not in the original SEP2-name roster:
    case kodakPanatomicX32, adoxSilvermax21, fomapan100, ilfordPan100
    case kodakPlusX125, agfaScala200, berggerBRF400, ilfordPan400, fujiNeopan400

    public var label: String {
        switch self {
        case .custom:         return "Custom"
        case .agfaAPX100:     return "Agfa APX 100"
        case .agfaAPX400:     return "Agfa APX 400"
        case .fujiAcros100:   return "Fuji Neopan Acros 100"
        case .fujiNeopan1600: return "Fuji Neopan 1600"
        case .ilfordPanF50:   return "Ilford Pan F Plus 50"
        case .ilfordFP4:      return "Ilford FP4 Plus 125"
        case .ilfordDelta100: return "Ilford Delta 100"
        case .ilfordDelta400: return "Ilford Delta 400"
        case .ilfordHP5:      return "Ilford HP5 Plus 400"
        case .ilfordXP2:      return "Ilford XP2 Super 400"
        case .ilfordDelta3200: return "Ilford Delta 3200"
        case .kodakTMax100:   return "Kodak 100 TMAX"
        case .kodakTMax400:   return "Kodak 400 TMAX"
        case .kodakBW400CN:   return "Kodak BW 400CN"
        case .kodakTriX400:   return "Kodak Tri-X 400"
        case .kodakP3200:     return "Kodak P3200 TMAX"
        case .rolleiOrtho25:  return "Rollei Ortho 25"
        case .rolleiRetro80s: return "Rollei Retro 80S"
        case .rolleiRetro100: return "Rollei Retro 100 Tonal"
        case .rolleiIR400:    return "Rollei IR 400"
        case .kodakPanatomicX32: return "Kodak Panatomic-X 32"
        case .adoxSilvermax21:   return "Adox Silvermax 21"
        case .fomapan100:        return "Fomapan 100 Classic"
        case .ilfordPan100:      return "Ilford Pan 100"
        case .kodakPlusX125:     return "Kodak Plus-X 125"
        case .agfaScala200:      return "Agfa Scala 200x"
        case .berggerBRF400:    return "Bergger BRF 400 Plus"
        case .ilfordPan400:      return "Ilford Pan 400"
        case .fujiNeopan400:     return "Fuji Neopan 400"
        }
    }

    /// Grain profile: (grains per pixel 1…500 — higher = finer/tighter,
    /// SEP's inverse mapping; softness 0 = hard crisp specks, 1 = soft
    /// blobs). Values are tuned by ISO class: slow ortho/pan films are
    /// nearly invisible fine, Tri-X is the iconic gritty mid, the 3200s
    /// are chunky. `custom` is the neutral starting point.
    /// MEASURED from SEP3's per-film grain defaults (2026-07-19; hardness
    /// -100..100 mapped to softness = (100 - hardness) / 200). Films SEP3
    /// does not carry (P3200, Ortho 25, Retro 80S, IR 400) keep their
    /// reconstructed values.
    public var grainProfile: (grainsPerPixel: Double, softness: Double) {
        switch self {
        case .custom:         return (250, 0.5)
        case .ilfordPanF50:   return (442, 0.295)
        case .agfaAPX100:     return (445, 0.125)
        case .fujiAcros100:   return (448, 0.77)
        case .ilfordDelta100: return (445, 0.115)
        case .ilfordFP4:      return (389, 0.23)
        case .kodakTMax100:   return (451, 0.63)
        case .rolleiRetro100: return (410, 0.99)
        case .agfaAPX400:     return (400, 0.375)
        case .ilfordDelta400: return (360, 0.115)
        case .ilfordHP5:      return (257, 0.5)
        case .ilfordXP2:      return (320, 0.715)
        case .kodakTMax400:   return (235, 0.0)
        case .kodakBW400CN:   return (312, 0.635)
        case .kodakTriX400:   return (330, 0.705)
        case .fujiNeopan1600: return (215, 0.925)
        case .ilfordDelta3200: return (170, 1.0)
        case .kodakPanatomicX32: return (465, 0.89)
        case .adoxSilvermax21:   return (402, 0.81)
        case .fomapan100:        return (378, 1.0)
        case .ilfordPan100:      return (460, 1.0)
        case .kodakPlusX125:     return (410, 0.035)
        case .agfaScala200:      return (489, 0.06)
        case .berggerBRF400:    return (304, 1.0)
        case .ilfordPan400:      return (326, 0.26)
        case .fujiNeopan400:     return (313, 0.26)
        case .rolleiOrtho25:  return (500, 0.6)
        case .rolleiRetro80s: return (415, 0.45)
        case .rolleiIR400:    return (310, 0.5)
        case .kodakP3200:     return (100, 0.4)
        }
    }
}

/// Seeded procedural film grain (FilmGrain.metal). Modeled on Silver Efex's
/// grain engine (`NewFilmType` grainSliderStrength/grainSliderSoftness plus
/// `Film_Grain_1`'s protect_hilights/protect_shadows, characterized by
/// bundle inspection — procedural, no scanned plates): grains-per-pixel
/// density, a soft↔hard kernel, and midtone weighting so grain thins out in
/// highlights and shadows like real film. Achromatic (applied to luminance).
public struct FilmGrainShaderParams: Codable, Equatable, Sendable {
    public var stock: FilmGrainStock
    /// SEP's "Grain per pixel": 1…500, HIGHER = finer, tighter grain.
    public var grainsPerPixel: Double
    /// 0 = hard crisp specks, 1 = soft blobs.
    public var softness: Double
    /// 0…1 — how strongly grain is suppressed near white.
    public var protectHighlights: Double
    /// 0…1 — how strongly grain is suppressed near black.
    public var protectShadows: Double
    /// Same seed reproduces the identical grain field.
    public var seed: Int
    /// Derive the seed per image from the source filename (see RoughBorder).
    public var varyPerImage: Bool

    public init(
        stock: FilmGrainStock = .custom,
        grainsPerPixel: Double? = nil,
        softness: Double? = nil,
        protectHighlights: Double = 0.15,
        protectShadows: Double = 0.15,
        seed: Int = 1,
        varyPerImage: Bool = false
    ) {
        self.stock = stock
        let profile = stock.grainProfile
        self.grainsPerPixel = max(1, min(500, grainsPerPixel ?? profile.grainsPerPixel))
        self.softness = max(0, min(1, softness ?? profile.softness))
        self.protectHighlights = max(0, min(1, protectHighlights))
        self.protectShadows = max(0, min(1, protectShadows))
        self.seed = seed
        self.varyPerImage = varyPerImage
    }

    private enum CodingKeys: String, CodingKey {
        case stock, grainsPerPixel, softness, protectHighlights, protectShadows
        case seed, varyPerImage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            // Raw-string decode so an unknown FUTURE stock falls back to
            // .custom instead of throwing — a throwing decode makes
            // PresetStore hide the preset from the library (house rule 4).
            stock: (try c.decodeIfPresent(String.self, forKey: .stock))
                .flatMap(FilmGrainStock.init(rawValue:)) ?? .custom,
            grainsPerPixel: try c.decodeIfPresent(Double.self, forKey: .grainsPerPixel),
            softness: try c.decodeIfPresent(Double.self, forKey: .softness),
            protectHighlights: try c.decodeIfPresent(Double.self, forKey: .protectHighlights) ?? 0.15,
            protectShadows: try c.decodeIfPresent(Double.self, forKey: .protectShadows) ?? 0.15,
            seed: try c.decodeIfPresent(Int.self, forKey: .seed) ?? 1,
            varyPerImage: try c.decodeIfPresent(Bool.self, forKey: .varyPerImage) ?? false
        )
    }

    /// Reset the grain sliders to the stock's profile (the picker behavior:
    /// choosing a film re-tunes the dials, which stay editable afterwards).
    public func applyingStockProfile(_ newStock: FilmGrainStock) -> FilmGrainShaderParams {
        FilmGrainShaderParams(
            stock: newStock,
            protectHighlights: protectHighlights,
            protectShadows: protectShadows,
            seed: seed,
            varyPerImage: varyPerImage
        )
    }
}

/// One tone-curve control point, input `x` -> output `y`, both normalized
/// 0...1. Matches SEP's `lacdata.points` schema (which is NOT x-sorted on
/// disk — the renderer sorts before interpolating).
public struct BWCurvePoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = max(0, min(1, x))
        self.y = max(0, min(1, y))
    }
}

/// Spectral-response profiles for the B&W Film effect — the SEP2 film
/// roster (same names as the Film Grain stocks; raw values kept identical
/// so the two enums can be unified once both PRs land). Each profile is a
/// set of six sensitivity values reconstructed from the film's documented
/// character — SEP3's own per-film curves are compiled into its binary and
/// not recoverable, so these are tuned analogues, not measurements.
/// Raw values are stored in presets — never rename or remove cases.
public enum BWFilmResponse: String, Codable, CaseIterable, Sendable {
    case custom
    case agfaAPX100, agfaAPX400
    case fujiAcros100, fujiNeopan1600
    case ilfordPanF50, ilfordFP4, ilfordDelta100, ilfordDelta400
    case ilfordHP5, ilfordXP2, ilfordDelta3200
    case kodakTMax100, kodakTMax400, kodakBW400CN, kodakTriX400, kodakP3200
    case rolleiOrtho25, rolleiRetro80s, rolleiRetro100, rolleiIR400
    // Films present in SEP3's own picker (measured 2026-07-19) that were
    // not in the original SEP2-name roster:
    case kodakPanatomicX32, adoxSilvermax21, fomapan100, ilfordPan100
    case kodakPlusX125, agfaScala200, berggerBRF400, ilfordPan400, fujiNeopan400

    public var label: String {
        switch self {
        case .custom:          return "Custom"
        case .agfaAPX100:      return "Agfa APX 100"
        case .agfaAPX400:      return "Agfa APX 400"
        case .fujiAcros100:    return "Fuji Neopan Acros 100"
        case .fujiNeopan1600:  return "Fuji Neopan 1600"
        case .ilfordPanF50:    return "Ilford Pan F Plus 50"
        case .ilfordFP4:       return "Ilford FP4 Plus 125"
        case .ilfordDelta100:  return "Ilford Delta 100"
        case .ilfordDelta400:  return "Ilford Delta 400"
        case .ilfordHP5:       return "Ilford HP5 Plus 400"
        case .ilfordXP2:       return "Ilford XP2 Super 400"
        case .ilfordDelta3200: return "Ilford Delta 3200"
        case .kodakTMax100:    return "Kodak 100 TMAX"
        case .kodakTMax400:    return "Kodak 400 TMAX"
        case .kodakBW400CN:    return "Kodak BW 400CN"
        case .kodakTriX400:    return "Kodak Tri-X 400"
        case .kodakP3200:      return "Kodak P3200 TMAX"
        case .rolleiOrtho25:   return "Rollei Ortho 25"
        case .rolleiRetro80s:  return "Rollei Retro 80S"
        case .rolleiRetro100:  return "Rollei Retro 100 Tonal"
        case .rolleiIR400:     return "Rollei IR 400"
        case .kodakPanatomicX32: return "Kodak Panatomic-X 32"
        case .adoxSilvermax21:   return "Adox Silvermax 21"
        case .fomapan100:        return "Fomapan 100 Classic"
        case .ilfordPan100:      return "Ilford Pan 100"
        case .kodakPlusX125:     return "Kodak Plus-X 125"
        case .agfaScala200:      return "Agfa Scala 200x"
        case .berggerBRF400:    return "Bergger BRF 400 Plus"
        case .ilfordPan400:      return "Ilford Pan 400"
        case .fujiNeopan400:     return "Fuji Neopan 400"
        }
    }

    /// (R, Ye, G, Cy, B, Mg) sensitivity values. Panchromatic films differ
    /// subtly (mostly in blue excess and red extension); the outliers are
    /// deliberately dramatic: Ortho 25 is red-blind, Retro 80S/IR 400 have
    /// extended red (IR approximating the Wood-effect look), Tri-X carries
    /// its iconic warm response.
    public var sensitivities: (r: Double, ye: Double, g: Double, cy: Double, b: Double, mg: Double) {
        switch self {
        case .custom:          return (0, 0, 0, 0, 0, 0)
        case .agfaAPX100:      return (-10, 5, 0, -5, -15, -5)
        case .agfaAPX400:      return (-5, 10, 5, -10, -20, 0)
        case .fujiAcros100:    return (-25, 0, 10, 5, -10, -10)
        case .fujiNeopan1600:  return (0, 10, 0, -10, -25, -5)
        case .ilfordPanF50:    return (-10, 15, 5, -10, -25, -5)
        case .ilfordFP4:       return (-5, 10, 0, -5, -20, 0)
        case .ilfordDelta100:  return (0, 5, 5, 0, -10, 0)
        case .ilfordDelta400:  return (0, 5, 0, 0, -12, 0)
        case .ilfordHP5:       return (5, 10, -5, -10, -18, 5)
        case .ilfordXP2:       return (0, 0, 0, 5, -5, 0)
        case .ilfordDelta3200: return (10, 5, -5, -15, -20, 5)
        case .kodakTMax100:    return (0, 0, 5, 5, -8, -5)
        case .kodakTMax400:    return (5, 5, 0, 0, -10, 0)
        case .kodakBW400CN:    return (0, 5, 0, 0, -8, 0)
        case .kodakTriX400:    return (10, 15, -10, -15, -25, 5)
        case .kodakP3200:      return (10, 10, -5, -15, -25, 10)
        case .rolleiOrtho25:   return (-85, -30, 15, 25, 20, -40)
        case .rolleiRetro80s:  return (20, 10, -10, -20, -30, 0)
        case .rolleiRetro100:  return (-5, 10, 0, -10, -25, 0)
        case .rolleiIR400:     return (60, 25, -20, -35, -45, 20)
        case .kodakPanatomicX32: return (-10, 10, 0, -5, -20, -5)
        case .adoxSilvermax21:   return (0, 5, 0, 0, -15, 0)
        case .fomapan100:        return (-5, 10, 0, -10, -25, -5)
        case .ilfordPan100:      return (0, 10, 0, -5, -20, 0)
        case .kodakPlusX125:     return (5, 15, -5, -10, -25, 0)
        case .agfaScala200:      return (0, 5, 5, 5, -10, 0)
        case .berggerBRF400:    return (5, 10, 0, -5, -15, 5)
        case .ilfordPan400:      return (5, 10, -5, -10, -20, 5)
        case .fujiNeopan400:     return (0, 10, 0, -10, -20, -5)
        }
    }

    /// The film's characteristic tone curve, MEASURED from Silver Efex Pro
    /// 3 itself (gray-ramp exports per film with grain zeroed, 2026-07-19 —
    /// tools/sep-measurement/). Values are the film's Levels & Curves
    /// response sampled at 7 interior points plus the black/white levels.
    /// nil for films SEP3 does not carry (kept from the SEP2 roster with
    /// reconstructed character) and for `.custom`.
    public var measuredCurve: (lowY: Double, highY: Double, points: [BWCurvePoint])? {
        switch self {
        case .ilfordPanF50:
            return (lowY: 0.000, highY: 0.976, points: [BWCurvePoint(x: 0.125, y: 0.083), BWCurvePoint(x: 0.251, y: 0.185), BWCurvePoint(x: 0.376, y: 0.311), BWCurvePoint(x: 0.502, y: 0.451), BWCurvePoint(x: 0.627, y: 0.601), BWCurvePoint(x: 0.753, y: 0.740), BWCurvePoint(x: 0.878, y: 0.866)])
        case .agfaAPX100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.090), BWCurvePoint(x: 0.251, y: 0.203), BWCurvePoint(x: 0.376, y: 0.335), BWCurvePoint(x: 0.502, y: 0.482), BWCurvePoint(x: 0.627, y: 0.624), BWCurvePoint(x: 0.753, y: 0.765), BWCurvePoint(x: 0.878, y: 0.889)])
        case .fujiAcros100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.094), BWCurvePoint(x: 0.251, y: 0.196), BWCurvePoint(x: 0.376, y: 0.310), BWCurvePoint(x: 0.502, y: 0.443), BWCurvePoint(x: 0.627, y: 0.600), BWCurvePoint(x: 0.753, y: 0.757), BWCurvePoint(x: 0.878, y: 0.890)])
        case .kodakTMax100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.000), BWCurvePoint(x: 0.251, y: 0.137), BWCurvePoint(x: 0.376, y: 0.298), BWCurvePoint(x: 0.502, y: 0.471), BWCurvePoint(x: 0.627, y: 0.639), BWCurvePoint(x: 0.753, y: 0.780), BWCurvePoint(x: 0.878, y: 0.898)])
        case .rolleiRetro100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.141), BWCurvePoint(x: 0.251, y: 0.267), BWCurvePoint(x: 0.376, y: 0.408), BWCurvePoint(x: 0.502, y: 0.573), BWCurvePoint(x: 0.627, y: 0.718), BWCurvePoint(x: 0.753, y: 0.847), BWCurvePoint(x: 0.878, y: 0.941)])
        case .ilfordFP4:
            return (lowY: 0.000, highY: 0.988, points: [BWCurvePoint(x: 0.125, y: 0.047), BWCurvePoint(x: 0.251, y: 0.161), BWCurvePoint(x: 0.376, y: 0.357), BWCurvePoint(x: 0.502, y: 0.565), BWCurvePoint(x: 0.627, y: 0.725), BWCurvePoint(x: 0.753, y: 0.839), BWCurvePoint(x: 0.878, y: 0.922)])
        case .ilfordDelta100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.059), BWCurvePoint(x: 0.251, y: 0.173), BWCurvePoint(x: 0.376, y: 0.333), BWCurvePoint(x: 0.502, y: 0.510), BWCurvePoint(x: 0.627, y: 0.675), BWCurvePoint(x: 0.753, y: 0.808), BWCurvePoint(x: 0.878, y: 0.910)])
        case .agfaAPX400:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.106), BWCurvePoint(x: 0.251, y: 0.220), BWCurvePoint(x: 0.376, y: 0.349), BWCurvePoint(x: 0.502, y: 0.490), BWCurvePoint(x: 0.627, y: 0.631), BWCurvePoint(x: 0.753, y: 0.769), BWCurvePoint(x: 0.878, y: 0.890)])
        case .ilfordDelta400:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.063), BWCurvePoint(x: 0.251, y: 0.153), BWCurvePoint(x: 0.376, y: 0.290), BWCurvePoint(x: 0.502, y: 0.475), BWCurvePoint(x: 0.627, y: 0.659), BWCurvePoint(x: 0.753, y: 0.804), BWCurvePoint(x: 0.878, y: 0.910)])
        case .ilfordHP5:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.059), BWCurvePoint(x: 0.251, y: 0.149), BWCurvePoint(x: 0.376, y: 0.286), BWCurvePoint(x: 0.502, y: 0.459), BWCurvePoint(x: 0.627, y: 0.647), BWCurvePoint(x: 0.753, y: 0.804), BWCurvePoint(x: 0.878, y: 0.914)])
        case .ilfordXP2:
            return (lowY: 0.000, highY: 0.988, points: [BWCurvePoint(x: 0.125, y: 0.000), BWCurvePoint(x: 0.251, y: 0.153), BWCurvePoint(x: 0.376, y: 0.337), BWCurvePoint(x: 0.502, y: 0.525), BWCurvePoint(x: 0.627, y: 0.702), BWCurvePoint(x: 0.753, y: 0.831), BWCurvePoint(x: 0.878, y: 0.922)])
        case .kodakTMax400:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.020), BWCurvePoint(x: 0.251, y: 0.102), BWCurvePoint(x: 0.376, y: 0.255), BWCurvePoint(x: 0.502, y: 0.467), BWCurvePoint(x: 0.627, y: 0.698), BWCurvePoint(x: 0.753, y: 0.855), BWCurvePoint(x: 0.878, y: 0.945)])
        case .kodakBW400CN:
            return (lowY: 0.000, highY: 0.988, points: [BWCurvePoint(x: 0.125, y: 0.008), BWCurvePoint(x: 0.251, y: 0.184), BWCurvePoint(x: 0.376, y: 0.353), BWCurvePoint(x: 0.502, y: 0.506), BWCurvePoint(x: 0.627, y: 0.647), BWCurvePoint(x: 0.753, y: 0.773), BWCurvePoint(x: 0.878, y: 0.886)])
        case .kodakTriX400:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.047), BWCurvePoint(x: 0.251, y: 0.173), BWCurvePoint(x: 0.376, y: 0.333), BWCurvePoint(x: 0.502, y: 0.518), BWCurvePoint(x: 0.627, y: 0.710), BWCurvePoint(x: 0.753, y: 0.875), BWCurvePoint(x: 0.878, y: 0.961)])
        case .fujiNeopan1600:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.071), BWCurvePoint(x: 0.251, y: 0.137), BWCurvePoint(x: 0.376, y: 0.231), BWCurvePoint(x: 0.502, y: 0.412), BWCurvePoint(x: 0.627, y: 0.639), BWCurvePoint(x: 0.753, y: 0.812), BWCurvePoint(x: 0.878, y: 0.922)])
        case .ilfordDelta3200:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.035), BWCurvePoint(x: 0.251, y: 0.098), BWCurvePoint(x: 0.376, y: 0.227), BWCurvePoint(x: 0.502, y: 0.463), BWCurvePoint(x: 0.627, y: 0.714), BWCurvePoint(x: 0.753, y: 0.875), BWCurvePoint(x: 0.878, y: 0.957)])
        case .kodakPanatomicX32:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.039), BWCurvePoint(x: 0.251, y: 0.180), BWCurvePoint(x: 0.376, y: 0.318), BWCurvePoint(x: 0.502, y: 0.455), BWCurvePoint(x: 0.627, y: 0.592), BWCurvePoint(x: 0.753, y: 0.729), BWCurvePoint(x: 0.878, y: 0.867)])
        case .adoxSilvermax21:
            return (lowY: 0.004, highY: 0.984, points: [BWCurvePoint(x: 0.125, y: 0.106), BWCurvePoint(x: 0.251, y: 0.237), BWCurvePoint(x: 0.376, y: 0.486), BWCurvePoint(x: 0.502, y: 0.682), BWCurvePoint(x: 0.627, y: 0.832), BWCurvePoint(x: 0.753, y: 0.921), BWCurvePoint(x: 0.878, y: 0.974)])
        case .fomapan100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.075), BWCurvePoint(x: 0.251, y: 0.196), BWCurvePoint(x: 0.376, y: 0.345), BWCurvePoint(x: 0.502, y: 0.600), BWCurvePoint(x: 0.627, y: 0.780), BWCurvePoint(x: 0.753, y: 0.910), BWCurvePoint(x: 0.878, y: 0.988)])
        case .ilfordPan100:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.118), BWCurvePoint(x: 0.251, y: 0.212), BWCurvePoint(x: 0.376, y: 0.357), BWCurvePoint(x: 0.502, y: 0.506), BWCurvePoint(x: 0.627, y: 0.682), BWCurvePoint(x: 0.753, y: 0.827), BWCurvePoint(x: 0.878, y: 0.922)])
        case .kodakPlusX125:
            return (lowY: 0.004, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.071), BWCurvePoint(x: 0.251, y: 0.176), BWCurvePoint(x: 0.376, y: 0.337), BWCurvePoint(x: 0.502, y: 0.514), BWCurvePoint(x: 0.627, y: 0.671), BWCurvePoint(x: 0.753, y: 0.796), BWCurvePoint(x: 0.878, y: 0.906)])
        case .agfaScala200:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.075), BWCurvePoint(x: 0.251, y: 0.220), BWCurvePoint(x: 0.376, y: 0.369), BWCurvePoint(x: 0.502, y: 0.506), BWCurvePoint(x: 0.627, y: 0.624), BWCurvePoint(x: 0.753, y: 0.729), BWCurvePoint(x: 0.878, y: 0.843)])
        case .berggerBRF400:
            return (lowY: 0.000, highY: 1.000, points: [BWCurvePoint(x: 0.125, y: 0.106), BWCurvePoint(x: 0.251, y: 0.247), BWCurvePoint(x: 0.376, y: 0.400), BWCurvePoint(x: 0.502, y: 0.541), BWCurvePoint(x: 0.627, y: 0.667), BWCurvePoint(x: 0.753, y: 0.784), BWCurvePoint(x: 0.878, y: 0.894)])
        case .ilfordPan400:
            return (lowY: 0.004, highY: 0.996, points: [BWCurvePoint(x: 0.125, y: 0.094), BWCurvePoint(x: 0.251, y: 0.204), BWCurvePoint(x: 0.376, y: 0.345), BWCurvePoint(x: 0.502, y: 0.498), BWCurvePoint(x: 0.627, y: 0.639), BWCurvePoint(x: 0.753, y: 0.780), BWCurvePoint(x: 0.878, y: 0.910)])
        case .fujiNeopan400:
            return (lowY: 0.004, highY: 0.996, points: [BWCurvePoint(x: 0.125, y: 0.114), BWCurvePoint(x: 0.251, y: 0.247), BWCurvePoint(x: 0.376, y: 0.384), BWCurvePoint(x: 0.502, y: 0.518), BWCurvePoint(x: 0.627, y: 0.663), BWCurvePoint(x: 0.753, y: 0.796), BWCurvePoint(x: 0.878, y: 0.906)])
        default: return nil
        }
    }
}

/// The 24-entry toning table from SEP3's FinishingAdjustments
/// (`toningPresets` "1"–"24"). Each preset sets the five toning dials;
/// values are reconstructions of the named darkroom process looks.
public enum BWToningPreset: Int, Codable, CaseIterable, Sendable {
    /// Sentinel for hand-edited toning dials (rawValue 0 is outside SEP's
    /// 1-24 table; older builds decode it tolerantly to .neutral).
    case custom = 0
    case neutral = 1
    case splitToner1 = 2, splitToner2 = 3
    case blueToner1 = 4, blueToner2 = 5, blueToner3 = 6
    case coffee1 = 7, coffee2 = 8, coffee3 = 9
    case copper1 = 10, copper2 = 11, copper3 = 12
    case selenium1 = 13, selenium2 = 14, selenium3 = 15
    case sepia1 = 16, sepia2 = 17, sepia3 = 18
    case cyan1 = 19, cyan2 = 20, cyan3 = 21
    case ambrotype1 = 22, ambrotype2 = 23, ambrotype3 = 24

    public var label: String {
        switch self {
        case .custom: return "Custom"
        case .neutral: return "Neutral"
        case .splitToner1: return "Split Toner 1"
        case .splitToner2: return "Split Toner 2"
        case .blueToner1: return "Blue Toner 1"
        case .blueToner2: return "Blue Toner 2"
        case .blueToner3: return "Blue Toner 3"
        case .coffee1: return "Coffee 1"
        case .coffee2: return "Coffee 2"
        case .coffee3: return "Coffee 3"
        case .copper1: return "Copper 1"
        case .copper2: return "Copper 2"
        case .copper3: return "Copper 3"
        case .selenium1: return "Selenium 1"
        case .selenium2: return "Selenium 2"
        case .selenium3: return "Selenium 3"
        case .sepia1: return "Sepia 1"
        case .sepia2: return "Sepia 2"
        case .sepia3: return "Sepia 3"
        case .cyan1: return "Cyan 1"
        case .cyan2: return "Cyan 2"
        case .cyan3: return "Cyan 3"
        case .ambrotype1: return "Ambrotype 1"
        case .ambrotype2: return "Ambrotype 2"
        case .ambrotype3: return "Ambrotype 3"
        }
    }

    /// (silver hue, silver strength, paper hue, paper strength, balance,
    /// overall strength) — SEP dial names: toneHueHigh/toneStrengthHigh/
    /// toneHueLow/toneStrengthLow/toneHueBalance/toningStrength.
    public var toning: (hueHigh: Double, strengthHigh: Double, hueLow: Double, strengthLow: Double, balance: Double, strength: Double) {
        switch self {
        case .custom:      return (40, 0, 40, 0, 0, 0)
        case .neutral:     return (40, 0, 40, 0, 0, 0)
        case .splitToner1: return (45, 20, 220, 25, 0, 50)
        case .splitToner2: return (200, 20, 40, 30, 10, 50)
        case .blueToner1:  return (220, 15, 215, 15, 0, 40)
        case .blueToner2:  return (220, 28, 215, 28, 0, 55)
        case .blueToner3:  return (222, 40, 215, 42, 0, 70)
        case .coffee1:     return (32, 18, 28, 22, 0, 40)
        case .coffee2:     return (32, 28, 28, 34, 0, 55)
        case .coffee3:     return (30, 38, 26, 46, 0, 70)
        case .copper1:     return (22, 20, 18, 24, 0, 40)
        case .copper2:     return (22, 32, 18, 36, 0, 55)
        case .copper3:     return (20, 44, 16, 48, 0, 70)
        case .selenium1:   return (290, 10, 280, 14, -10, 35)
        case .selenium2:   return (290, 16, 280, 22, -10, 50)
        case .selenium3:   return (288, 24, 278, 30, -10, 65)
        case .sepia1:      return (38, 22, 34, 28, 5, 45)
        case .sepia2:      return (38, 32, 34, 40, 5, 60)
        case .sepia3:      return (36, 42, 32, 52, 5, 75)
        case .cyan1:       return (190, 16, 188, 18, 0, 40)
        case .cyan2:       return (190, 26, 188, 30, 0, 55)
        case .cyan3:       return (192, 36, 186, 42, 0, 70)
        case .ambrotype1:  return (90, 8, 70, 14, -15, 40)
        case .ambrotype2:  return (90, 12, 70, 20, -15, 55)
        case .ambrotype3:  return (88, 16, 66, 26, -15, 70)
        }
    }
}

/// Silver-Efex-style black-and-white conversion (BWFilm.metal). Modeled on
/// the SilverEfexParams pipeline characterized by bundle inspection, minus
/// the ColorFilter block (dropped by design):
///   1. Six-channel spectral sensitivity (R/Ye/G/Cy/B/Mg, SEP `sens*`)
///      weights how each hue renders into gray.
///   2. Zone tonality (SEP GlobalAdjustments): brightness global +
///      highlights/midtones/shadows, contrast, protect highlights/shadows.
///   3. Tone curve (SEP `lacdata`): gamma + black/white nodes + control
///      points, CPU-baked to a 256-entry LUT texture.
/// All values are UI-scale, matching SEP's own storage (no normalization).
public struct BWFilmShaderParams: Codable, Equatable, Sendable {
    /// Which film response the sensitivity dials were last set from.
    public var response: BWFilmResponse

    // Spectral sensitivity, -100...100, 0 = neutral (Rec.601 luma only).
    public var sensRed: Double
    public var sensYellow: Double
    public var sensGreen: Double
    public var sensCyan: Double
    public var sensBlue: Double
    public var sensMagenta: Double

    // Zone tonality, -100...100 (protect dials 0...100).
    public var brightness: Double
    public var brightnessHighlights: Double
    public var brightnessMidtones: Double
    public var brightnessShadows: Double
    public var contrast: Double
    public var protectHighlights: Double
    public var protectShadows: Double

    // Structure — multi-scale local contrast (SEP GlobalAdjustments).
    public var structure: Double            // -100 (soften) ... 100
    public var structureHighlights: Double  // -100...100 zone boosts
    public var structureMidtones: Double
    public var structureShadows: Double
    public var fineStructure: Double        // 0...100

    // Finishing — toning (SEP FinishingAdjustments).
    public var toningPreset: BWToningPreset
    public var toningStrength: Double    // 0...100 overall
    public var toneHueHigh: Double       // Silver Hue, 0...360
    public var toneStrengthHigh: Double  // Silver Toning, 0...100
    public var toneHueLow: Double        // Paper Hue, 0...360
    public var toneStrengthLow: Double   // Paper Toning, 0...100
    public var toneBalance: Double       // -100...100 silver<->paper

    // Finishing — vignette.
    public var vigStrength: Double       // -100 (darken) ... 100 (lighten)
    public var vigSize: Double           // 0...100 radius
    public var vigShape: Double          // 2 (circle) ... 4.5 (rectangle)

    // Finishing — burn edges, per edge: strength/size/transition 0...100.
    public var beStrengthTop: Double
    public var beStrengthBottom: Double
    public var beStrengthLeft: Double
    public var beStrengthRight: Double
    public var beSizeTop: Double
    public var beSizeBottom: Double
    public var beSizeLeft: Double
    public var beSizeRight: Double
    public var beTransitionTop: Double
    public var beTransitionBottom: Double
    public var beTransitionLeft: Double
    public var beTransitionRight: Double

    // Tone curve (lacdata-compatible).
    public var curveGamma: Double        // -1...1, 0 neutral, + brightens mids
    public var curveLowX: Double         // black point input
    public var curveLowY: Double         // black point output (lift)
    public var curveHighX: Double        // white point input
    public var curveHighY: Double        // white point output (cap)
    public var curvePoints: [BWCurvePoint]

    public init(
        response: BWFilmResponse = .custom,
        sensRed: Double = 0, sensYellow: Double = 0, sensGreen: Double = 0,
        sensCyan: Double = 0, sensBlue: Double = 0, sensMagenta: Double = 0,
        brightness: Double = 0, brightnessHighlights: Double = 0,
        brightnessMidtones: Double = 0, brightnessShadows: Double = 0,
        contrast: Double = 0, protectHighlights: Double = 0, protectShadows: Double = 0,
        structure: Double = 0, structureHighlights: Double = 0,
        structureMidtones: Double = 0, structureShadows: Double = 0,
        fineStructure: Double = 0,
        toningPreset: BWToningPreset = .neutral, toningStrength: Double = 0,
        toneHueHigh: Double = 40, toneStrengthHigh: Double = 0,
        toneHueLow: Double = 40, toneStrengthLow: Double = 0, toneBalance: Double = 0,
        vigStrength: Double = 0, vigSize: Double = 50, vigShape: Double = 3,
        beStrengthTop: Double = 0, beStrengthBottom: Double = 0,
        beStrengthLeft: Double = 0, beStrengthRight: Double = 0,
        beSizeTop: Double = 25, beSizeBottom: Double = 25,
        beSizeLeft: Double = 25, beSizeRight: Double = 25,
        beTransitionTop: Double = 50, beTransitionBottom: Double = 50,
        beTransitionLeft: Double = 50, beTransitionRight: Double = 50,
        curveGamma: Double = 0, curveLowX: Double = 0, curveLowY: Double = 0,
        curveHighX: Double = 1, curveHighY: Double = 1,
        curvePoints: [BWCurvePoint] = []
    ) {
        func clampSens(_ v: Double) -> Double { max(-100, min(100, v)) }
        self.response = response
        self.sensRed = clampSens(sensRed)
        self.sensYellow = clampSens(sensYellow)
        self.sensGreen = clampSens(sensGreen)
        self.sensCyan = clampSens(sensCyan)
        self.sensBlue = clampSens(sensBlue)
        self.sensMagenta = clampSens(sensMagenta)
        self.brightness = clampSens(brightness)
        self.brightnessHighlights = clampSens(brightnessHighlights)
        self.brightnessMidtones = clampSens(brightnessMidtones)
        self.brightnessShadows = clampSens(brightnessShadows)
        self.contrast = clampSens(contrast)
        self.protectHighlights = max(0, min(100, protectHighlights))
        self.protectShadows = max(0, min(100, protectShadows))
        self.structure = clampSens(structure)
        self.structureHighlights = clampSens(structureHighlights)
        self.structureMidtones = clampSens(structureMidtones)
        self.structureShadows = clampSens(structureShadows)
        self.fineStructure = max(0, min(100, fineStructure))
        func clamp01_100(_ v: Double) -> Double { max(0, min(100, v)) }
        func clampHue(_ v: Double) -> Double { max(0, min(360, v)) }
        self.toningPreset = toningPreset
        self.toningStrength = clamp01_100(toningStrength)
        self.toneHueHigh = clampHue(toneHueHigh)
        self.toneStrengthHigh = clamp01_100(toneStrengthHigh)
        self.toneHueLow = clampHue(toneHueLow)
        self.toneStrengthLow = clamp01_100(toneStrengthLow)
        self.toneBalance = clampSens(toneBalance)
        self.vigStrength = clampSens(vigStrength)
        self.vigSize = clamp01_100(vigSize)
        self.vigShape = max(1, min(5, vigShape))
        self.beStrengthTop = clamp01_100(beStrengthTop)
        self.beStrengthBottom = clamp01_100(beStrengthBottom)
        self.beStrengthLeft = clamp01_100(beStrengthLeft)
        self.beStrengthRight = clamp01_100(beStrengthRight)
        self.beSizeTop = clamp01_100(beSizeTop)
        self.beSizeBottom = clamp01_100(beSizeBottom)
        self.beSizeLeft = clamp01_100(beSizeLeft)
        self.beSizeRight = clamp01_100(beSizeRight)
        self.beTransitionTop = clamp01_100(beTransitionTop)
        self.beTransitionBottom = clamp01_100(beTransitionBottom)
        self.beTransitionLeft = clamp01_100(beTransitionLeft)
        self.beTransitionRight = clamp01_100(beTransitionRight)
        self.curveGamma = max(-1, min(1, curveGamma))
        self.curveLowX = max(0, min(1, curveLowX))
        self.curveLowY = max(0, min(1, curveLowY))
        self.curveHighX = max(0, min(1, curveHighX))
        self.curveHighY = max(0, min(1, curveHighY))
        self.curvePoints = curvePoints
    }

    private enum CodingKeys: String, CodingKey {
        case response
        case sensRed, sensYellow, sensGreen, sensCyan, sensBlue, sensMagenta
        case brightness, brightnessHighlights, brightnessMidtones, brightnessShadows
        case contrast, protectHighlights, protectShadows
        case structure, structureHighlights, structureMidtones, structureShadows
        case fineStructure
        case toningPreset, toningStrength, toneHueHigh, toneStrengthHigh
        case toneHueLow, toneStrengthLow, toneBalance
        case vigStrength, vigSize, vigShape
        case beStrengthTop, beStrengthBottom, beStrengthLeft, beStrengthRight
        case beSizeTop, beSizeBottom, beSizeLeft, beSizeRight
        case beTransitionTop, beTransitionBottom, beTransitionLeft, beTransitionRight
        case curveGamma, curveLowX, curveLowY, curveHighX, curveHighY, curvePoints
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            // Decode via raw string so an UNKNOWN future film falls back to
            // .custom instead of throwing — a throwing decode makes
            // PresetStore hide the preset from the library (house rule 4).
            response: (try c.decodeIfPresent(String.self, forKey: .response))
                .flatMap(BWFilmResponse.init(rawValue:)) ?? .custom,
            sensRed: try c.decodeIfPresent(Double.self, forKey: .sensRed) ?? 0,
            sensYellow: try c.decodeIfPresent(Double.self, forKey: .sensYellow) ?? 0,
            sensGreen: try c.decodeIfPresent(Double.self, forKey: .sensGreen) ?? 0,
            sensCyan: try c.decodeIfPresent(Double.self, forKey: .sensCyan) ?? 0,
            sensBlue: try c.decodeIfPresent(Double.self, forKey: .sensBlue) ?? 0,
            sensMagenta: try c.decodeIfPresent(Double.self, forKey: .sensMagenta) ?? 0,
            brightness: try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0,
            brightnessHighlights: try c.decodeIfPresent(Double.self, forKey: .brightnessHighlights) ?? 0,
            brightnessMidtones: try c.decodeIfPresent(Double.self, forKey: .brightnessMidtones) ?? 0,
            brightnessShadows: try c.decodeIfPresent(Double.self, forKey: .brightnessShadows) ?? 0,
            contrast: try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 0,
            protectHighlights: try c.decodeIfPresent(Double.self, forKey: .protectHighlights) ?? 0,
            protectShadows: try c.decodeIfPresent(Double.self, forKey: .protectShadows) ?? 0,
            structure: try c.decodeIfPresent(Double.self, forKey: .structure) ?? 0,
            structureHighlights: try c.decodeIfPresent(Double.self, forKey: .structureHighlights) ?? 0,
            structureMidtones: try c.decodeIfPresent(Double.self, forKey: .structureMidtones) ?? 0,
            structureShadows: try c.decodeIfPresent(Double.self, forKey: .structureShadows) ?? 0,
            fineStructure: try c.decodeIfPresent(Double.self, forKey: .fineStructure) ?? 0,
            toningPreset: try c.decodeIfPresent(BWToningPreset.self, forKey: .toningPreset) ?? .neutral,
            toningStrength: try c.decodeIfPresent(Double.self, forKey: .toningStrength) ?? 0,
            toneHueHigh: try c.decodeIfPresent(Double.self, forKey: .toneHueHigh) ?? 40,
            toneStrengthHigh: try c.decodeIfPresent(Double.self, forKey: .toneStrengthHigh) ?? 0,
            toneHueLow: try c.decodeIfPresent(Double.self, forKey: .toneHueLow) ?? 40,
            toneStrengthLow: try c.decodeIfPresent(Double.self, forKey: .toneStrengthLow) ?? 0,
            toneBalance: try c.decodeIfPresent(Double.self, forKey: .toneBalance) ?? 0,
            vigStrength: try c.decodeIfPresent(Double.self, forKey: .vigStrength) ?? 0,
            vigSize: try c.decodeIfPresent(Double.self, forKey: .vigSize) ?? 50,
            vigShape: try c.decodeIfPresent(Double.self, forKey: .vigShape) ?? 3,
            beStrengthTop: try c.decodeIfPresent(Double.self, forKey: .beStrengthTop) ?? 0,
            beStrengthBottom: try c.decodeIfPresent(Double.self, forKey: .beStrengthBottom) ?? 0,
            beStrengthLeft: try c.decodeIfPresent(Double.self, forKey: .beStrengthLeft) ?? 0,
            beStrengthRight: try c.decodeIfPresent(Double.self, forKey: .beStrengthRight) ?? 0,
            beSizeTop: try c.decodeIfPresent(Double.self, forKey: .beSizeTop) ?? 25,
            beSizeBottom: try c.decodeIfPresent(Double.self, forKey: .beSizeBottom) ?? 25,
            beSizeLeft: try c.decodeIfPresent(Double.self, forKey: .beSizeLeft) ?? 25,
            beSizeRight: try c.decodeIfPresent(Double.self, forKey: .beSizeRight) ?? 25,
            beTransitionTop: try c.decodeIfPresent(Double.self, forKey: .beTransitionTop) ?? 50,
            beTransitionBottom: try c.decodeIfPresent(Double.self, forKey: .beTransitionBottom) ?? 50,
            beTransitionLeft: try c.decodeIfPresent(Double.self, forKey: .beTransitionLeft) ?? 50,
            beTransitionRight: try c.decodeIfPresent(Double.self, forKey: .beTransitionRight) ?? 50,
            curveGamma: try c.decodeIfPresent(Double.self, forKey: .curveGamma) ?? 0,
            curveLowX: try c.decodeIfPresent(Double.self, forKey: .curveLowX) ?? 0,
            curveLowY: try c.decodeIfPresent(Double.self, forKey: .curveLowY) ?? 0,
            curveHighX: try c.decodeIfPresent(Double.self, forKey: .curveHighX) ?? 1,
            curveHighY: try c.decodeIfPresent(Double.self, forKey: .curveHighY) ?? 1,
            curvePoints: try c.decodeIfPresent([BWCurvePoint].self, forKey: .curvePoints) ?? []
        )
    }

    /// Set the five toning dials + overall strength from a toning preset
    /// (SEP's 24-entry table); everything else is untouched.
    public func applyingToningPreset(_ preset: BWToningPreset) -> BWFilmShaderParams {
        var updated = self
        let t = preset.toning
        updated.toningPreset = preset
        updated.toneHueHigh = t.hueHigh
        updated.toneStrengthHigh = t.strengthHigh
        updated.toneHueLow = t.hueLow
        updated.toneStrengthLow = t.strengthLow
        updated.toneBalance = t.balance
        updated.toningStrength = t.strength
        return updated
    }

    /// Set the six sensitivity dials to a film response profile (the picker
    /// behavior: choosing a film re-tunes the dials, which stay editable —
    /// tonality and curve settings are left untouched).
    public func applyingResponse(_ newResponse: BWFilmResponse) -> BWFilmShaderParams {
        var updated = self
        let s = newResponse.sensitivities
        updated.response = newResponse
        updated.sensRed = s.r
        updated.sensYellow = s.ye
        updated.sensGreen = s.g
        updated.sensCyan = s.cy
        updated.sensBlue = s.b
        updated.sensMagenta = s.mg
        // A film's Levels & Curves is part of its character (SEP replaces
        // the curve on film selection). Measured films install their
        // measured curve; unmeasured films reset to identity; `.custom`
        // leaves the user's curve untouched.
        if let curve = newResponse.measuredCurve {
            updated.curveGamma = 0
            updated.curveLowX = 0
            updated.curveLowY = curve.lowY
            updated.curveHighX = 1
            updated.curveHighY = curve.highY
            updated.curvePoints = curve.points
        } else if newResponse != .custom {
            updated.curveGamma = 0
            updated.curveLowX = 0
            updated.curveLowY = 0
            updated.curveHighX = 1
            updated.curveHighY = 1
            updated.curvePoints = []
        }
        return updated
    }
}

public enum ShaderStyleParams: Codable, Equatable, Sendable {
    case ascii(ASCIIShaderParams)
    case crimewave(CrimewaveShaderParams)
    case narc(NarcShaderParams)
    case shiba(ShibaShaderParams)
    case pixelSort(PixelSortShaderParams)
    case distantPast(DistantPastShaderParams)
    case crt(CRTShaderParams)
    case halftone(HalftoneShaderParams)
    case kuwahara(KuwaharaShaderParams)
    case roughBorder(RoughBorderShaderParams)
    case filmGrain(FilmGrainShaderParams)
    case bwFilm(BWFilmShaderParams)

    private enum CodingKeys: String, CodingKey {
        case type, params
    }

    public var style: ShaderStyle {
        switch self {
        case .ascii: return .ascii
        case .crimewave: return .crimewave
        case .narc: return .narc
        case .shiba: return .shiba
        case .pixelSort: return .pixelSort
        case .distantPast: return .distantPast
        case .crt: return .crt
        case .halftone: return .halftone
        case .kuwahara: return .kuwahara
        case .roughBorder: return .roughBorder
        case .filmGrain: return .filmGrain
        case .bwFilm: return .bwFilm
        }
    }

    public static func `default`(for style: ShaderStyle) -> ShaderStyleParams {
        switch style {
        case .ascii: return .ascii(ASCIIShaderParams())
        case .crimewave: return .crimewave(CrimewaveShaderParams())
        case .narc: return .narc(NarcShaderParams())
        case .shiba: return .shiba(ShibaShaderParams())
        case .pixelSort: return .pixelSort(PixelSortShaderParams())
        case .distantPast: return .distantPast(DistantPastShaderParams())
        case .crt: return .crt(CRTShaderParams())
        case .halftone: return .halftone(HalftoneShaderParams())
        case .kuwahara: return .kuwahara(KuwaharaShaderParams())
        case .roughBorder: return .roughBorder(RoughBorderShaderParams())
        case .filmGrain: return .filmGrain(FilmGrainShaderParams())
        case .bwFilm: return .bwFilm(BWFilmShaderParams())
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "ascii":
            self = .ascii(try container.decode(ASCIIShaderParams.self, forKey: .params))
        case "crimewave":
            self = .crimewave(try container.decode(CrimewaveShaderParams.self, forKey: .params))
        case "narc":
            self = .narc(try container.decode(NarcShaderParams.self, forKey: .params))
        case "shiba":
            self = .shiba(try container.decode(ShibaShaderParams.self, forKey: .params))
        case "pixelSort":
            self = .pixelSort(try container.decode(PixelSortShaderParams.self, forKey: .params))
        case "distantPast":
            self = .distantPast(try container.decode(DistantPastShaderParams.self, forKey: .params))
        case "crt":
            self = .crt(try container.decode(CRTShaderParams.self, forKey: .params))
        case "halftone":
            self = .halftone(try container.decode(HalftoneShaderParams.self, forKey: .params))
        case "kuwahara":
            self = .kuwahara(try container.decode(KuwaharaShaderParams.self, forKey: .params))
        case "roughBorder":
            self = .roughBorder(try container.decode(RoughBorderShaderParams.self, forKey: .params))
        case "filmGrain":
            self = .filmGrain(try container.decode(FilmGrainShaderParams.self, forKey: .params))
        case "bwFilm":
            self = .bwFilm(try container.decode(BWFilmShaderParams.self, forKey: .params))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container,
                debugDescription: "Unknown shader style: \(type)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .ascii(let params):
            try container.encode("ascii", forKey: .type)
            try container.encode(params, forKey: .params)
        case .crimewave(let params):
            try container.encode("crimewave", forKey: .type)
            try container.encode(params, forKey: .params)
        case .narc(let params):
            try container.encode("narc", forKey: .type)
            try container.encode(params, forKey: .params)
        case .shiba(let params):
            try container.encode("shiba", forKey: .type)
            try container.encode(params, forKey: .params)
        case .pixelSort(let params):
            try container.encode("pixelSort", forKey: .type)
            try container.encode(params, forKey: .params)
        case .distantPast(let params):
            try container.encode("distantPast", forKey: .type)
            try container.encode(params, forKey: .params)
        case .crt(let params):
            try container.encode("crt", forKey: .type)
            try container.encode(params, forKey: .params)
        case .halftone(let params):
            try container.encode("halftone", forKey: .type)
            try container.encode(params, forKey: .params)
        case .kuwahara(let params):
            try container.encode("kuwahara", forKey: .type)
            try container.encode(params, forKey: .params)
        case .roughBorder(let params):
            try container.encode("roughBorder", forKey: .type)
            try container.encode(params, forKey: .params)
        case .filmGrain(let params):
            try container.encode("filmGrain", forKey: .type)
            try container.encode(params, forKey: .params)
        case .bwFilm(let params):
            try container.encode("bwFilm", forKey: .type)
            try container.encode(params, forKey: .params)
        }
    }
}

public struct ShaderLayerParams: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var enabled: Bool
    public var style: ShaderStyle
    /// Per-effect "fill": how much the shader transformation bleeds through
    /// vs. the pass-through source, consumed internally by each shader
    /// (e.g. `ShaderRenderer.applyASCII` lerps with this). Orthogonal to
    /// `opacity` which controls the final compose step onto the pipeline.
    public var intensity: Double
    public var params: ShaderStyleParams
    /// Layer-stack opacity consumed by `LayerCompositor.compose` when
    /// laying the shader's rendered output onto the current pipeline
    /// buffer. Default 1.0 preserves pre-blend-modes behaviour.
    public var opacity: Double
    /// Blend mode used by the final compose. `.normal` at opacity 1.0
    /// matches the pre-blend-modes pipeline exactly.
    public var blendMode: LayerBlendMode

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        style: ShaderStyle = .ascii,
        intensity: Double = 1.0,
        params: ShaderStyleParams? = nil,
        opacity: Double = 1.0,
        blendMode: LayerBlendMode = .normal
    ) {
        self.id = id
        self.enabled = enabled
        self.style = style
        if let params {
            if params.style == style {
                self.params = params
            } else {
                assertionFailure("ShaderLayerParams params must match style")
                self.params = ShaderStyleParams.default(for: style)
            }
        } else {
            self.params = ShaderStyleParams.default(for: style)
        }
        self.intensity = max(0, min(1, intensity))
        self.opacity = max(0, min(1, opacity))
        self.blendMode = blendMode
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, style, intensity, params, opacity, blendMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedStyle = try container.decode(ShaderStyle.self, forKey: .style)
        let decodedParams = try container.decodeIfPresent(ShaderStyleParams.self, forKey: .params)
            ?? ShaderStyleParams.default(for: decodedStyle)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            style: decodedStyle,
            intensity: try container.decodeIfPresent(Double.self, forKey: .intensity) ?? 1.0,
            params: decodedParams,
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0,
            blendMode: try container.decodeIfPresent(LayerBlendMode.self, forKey: .blendMode) ?? .normal
        )
    }

    public func withStyle(_ style: ShaderStyle) -> ShaderLayerParams {
        ShaderLayerParams(
            id: id,
            enabled: enabled,
            style: style,
            intensity: intensity,
            params: style == self.style ? params : ShaderStyleParams.default(for: style),
            opacity: opacity,
            blendMode: blendMode
        )
    }

    public func withParams(_ params: ShaderStyleParams) -> ShaderLayerParams {
        ShaderLayerParams(
            id: id,
            enabled: enabled,
            style: params.style,
            intensity: intensity,
            params: params,
            opacity: opacity,
            blendMode: blendMode
        )
    }
}

// MARK: - Adaptive JPEG

/// How Adaptive JPEG ("Optimize JPEG") chooses its encode quality. Raw values
/// are stored in presets — never rename or remove cases (house rule 3).
public enum AdaptiveJPEGMode: String, Codable, CaseIterable, Sendable {
    /// Favours quality over file size.
    case preserve
    /// Default: a middle trade-off between file size and quality.
    case balanced
    /// Favours smaller files over quality.
    case compact
    /// Search for the highest quality whose file stays within `targetKB`.
    case targetSize

    public var label: String {
        switch self {
        case .preserve: return AdaptiveJPEGCopy.optionPreserve
        case .balanced: return AdaptiveJPEGCopy.optionBalanced
        case .compact: return AdaptiveJPEGCopy.optionCompact
        case .targetSize: return AdaptiveJPEGCopy.optionTargetSize
        }
    }
}

/// Export-time JPEG encode strategy. It does not change pixels; the export
/// path reads it to pick the JPEG quality (see `AdaptiveJPEGMode`).
///
/// It lives in `ProcessingConfig.jpegOptimization` (an Output setting). It was
/// briefly a layer (v3.1.0), so `CompositionLayer.adaptiveJPEG` still decodes;
/// `ProcessingConfig` migrates such layers into the setting on decode and the
/// UI can no longer create them.
public struct AdaptiveJPEGLayerParams: Identifiable, Codable, Equatable, Sendable {
    /// Allowed `targetKB` range. KB are decimal (1 KB = 1000 bytes), so the
    /// upper bound is 1 GB.
    public static let targetKBRange: ClosedRange<Int> = 1...1_000_000
    public static let defaultTargetKB = 1000

    public let id: UUID
    public var enabled: Bool
    public var mode: AdaptiveJPEGMode
    /// Size budget in decimal kilobytes (1 KB = 1000 bytes). Only consulted
    /// when `mode == .targetSize`, but always persisted so switching modes
    /// in the UI keeps the user's number. Always within `targetKBRange`, on
    /// init, decode and mutation alike, so `targetKB * 1000` cannot overflow.
    public var targetKB: Int {
        didSet {
            let clamped = Self.clampedTargetKB(targetKB)
            if clamped != targetKB { targetKB = clamped }
        }
    }

    private static func clampedTargetKB(_ value: Int) -> Int {
        max(targetKBRange.lowerBound, min(targetKBRange.upperBound, value))
    }

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        mode: AdaptiveJPEGMode = .balanced,
        targetKB: Int = AdaptiveJPEGLayerParams.defaultTargetKB
    ) {
        self.id = id
        self.enabled = enabled
        self.mode = mode
        self.targetKB = Self.clampedTargetKB(targetKB)
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, mode, targetKB
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            enabled: try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true,
            // Raw-string decode so an unknown FUTURE mode falls back instead
            // of throwing — a throwing decode makes PresetStore hide the
            // preset from the library (house rule 3).
            mode: (try container.decodeIfPresent(String.self, forKey: .mode))
                .flatMap(AdaptiveJPEGMode.init(rawValue:)) ?? .balanced,
            targetKB: try container.decodeIfPresent(Int.self, forKey: .targetKB)
                ?? AdaptiveJPEGLayerParams.defaultTargetKB
        )
    }
}

// MARK: - CompositionLayer

public enum CompositionLayer: Identifiable, Codable, Equatable, Sendable {
    case border(BorderLayerParams)
    case padding(PaddingLayerParams)
    case canvas(CanvasLayerParams)
    case resize(ResizeLayerParams)
    case overlay(OverlayLayerParams)
    case orientation(OrientationLayerParams)
    case caption(CaptionLayerParams)
    case dither(DitherLayerParams)
    case aspectRatio(AspectRatioLayerParams)
    case lut(LUTLayerParams)
    case shader(ShaderLayerParams)
    case gpuEffect(GPUEffectLayerParams)
    case adaptiveJPEG(AdaptiveJPEGLayerParams)

    public var id: UUID {
        switch self {
        case .border(let p): return p.id
        case .padding(let p): return p.id
        case .canvas(let p): return p.id
        case .resize(let p): return p.id
        case .overlay(let p): return p.id
        case .orientation(let p): return p.id
        case .caption(let p): return p.id
        case .dither(let p): return p.id
        case .aspectRatio(let p): return p.id
        case .lut(let p): return p.id
        case .shader(let p): return p.id
        case .gpuEffect(let p): return p.id
        case .adaptiveJPEG(let p): return p.id
        }
    }

    public var label: String {
        switch self {
        case .border: return "Border"
        case .padding: return "Padding"
        case .canvas: return "Canvas"
        case .resize: return "Resize"
        case .overlay(let p): return p.kind == .frame ? "Frame" : "Texture"
        case .orientation: return "Orientation"
        case .caption: return "Caption"
        case .dither: return "Dither"
        case .aspectRatio: return "Aspect Ratio"
        case .lut: return "LUT"
        case .shader(let p): return p.style.label
        case .gpuEffect(let p): return p.kind.label
        case .adaptiveJPEG: return "Adaptive JPEG"
        }
    }

    public var isEnabled: Bool {
        get {
            switch self {
            case .border(let p): return p.enabled
            case .padding(let p): return p.enabled
            case .canvas(let p): return p.enabled
            case .resize(let p): return p.enabled
            case .overlay(let p): return p.enabled
            case .orientation(let p): return p.enabled
            case .caption(let p): return p.enabled
            case .dither(let p): return p.enabled
            case .aspectRatio(let p): return p.enabled
            case .lut(let p): return p.enabled
            case .shader(let p): return p.enabled
            case .gpuEffect(let p): return p.enabled
            case .adaptiveJPEG(let p): return p.enabled
            }
        }
        set {
            switch self {
            case .border(var p):
                p.enabled = newValue
                self = .border(p)
            case .padding(var p):
                p.enabled = newValue
                self = .padding(p)
            case .canvas(var p):
                p.enabled = newValue
                self = .canvas(p)
            case .resize(var p):
                p.enabled = newValue
                self = .resize(p)
            case .overlay(var p):
                p.enabled = newValue
                self = .overlay(p)
            case .orientation(var p):
                p.enabled = newValue
                self = .orientation(p)
            case .caption(var p):
                p.enabled = newValue
                self = .caption(p)
            case .dither(var p):
                p.enabled = newValue
                self = .dither(p)
            case .aspectRatio(var p):
                p.enabled = newValue
                self = .aspectRatio(p)
            case .lut(var p):
                p.enabled = newValue
                self = .lut(p)
            case .shader(var p):
                p.enabled = newValue
                self = .shader(p)
            case .gpuEffect(var p):
                p.enabled = newValue
                self = .gpuEffect(p)
            case .adaptiveJPEG(var p):
                p.enabled = newValue
                self = .adaptiveJPEG(p)
            }
        }
    }

    public var iconName: String {
        switch self {
        case .border: return "square.dashed"
        case .padding: return "arrow.up.left.and.arrow.down.right"
        case .canvas: return "rectangle.on.rectangle"
        case .resize: return "arrow.down.right.and.arrow.up.left"
        case .overlay(let p): return p.kind.menuIcon
        case .orientation: return "rotate.right"
        case .caption: return "textformat"
        case .dither: return "circle.dotted"
        case .aspectRatio: return "aspectratio"
        case .lut: return "camera.filters"
        // Per-style / per-kind icons: the row shows the same symbol as the
        // add-layer menu entry that created it (see `LayerCatalog`).
        case .shader(let p): return p.style.menuIcon
        case .gpuEffect(let p): return p.kind.menuIcon
        case .adaptiveJPEG: return "photo.badge.arrow.down"
        }
    }

    public var layerSummary: String {
        switch self {
        case .lut(let p): return p.lutName.isEmpty ? "None" : p.lutName
        case .shader(let p): return p.style.label
        case .gpuEffect(let p): return p.kind.label
        case .adaptiveJPEG(let p):
            return p.mode == .targetSize ? "\(p.mode.label) · \(p.targetKB) KB" : p.mode.label
        default: return ""
        }
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case type, params
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "border":
            self = .border(try container.decode(BorderLayerParams.self, forKey: .params))
        case "padding":
            self = .padding(try container.decode(PaddingLayerParams.self, forKey: .params))
        case "canvas":
            self = .canvas(try container.decode(CanvasLayerParams.self, forKey: .params))
        case "resize":
            self = .resize(try container.decode(ResizeLayerParams.self, forKey: .params))
        case "overlay":
            self = .overlay(try container.decode(OverlayLayerParams.self, forKey: .params))
        case "orientation":
            self = .orientation(try container.decode(OrientationLayerParams.self, forKey: .params))
        case "caption":
            self = .caption(try container.decode(CaptionLayerParams.self, forKey: .params))
        case "dither":
            self = .dither(try container.decode(DitherLayerParams.self, forKey: .params))
        case "aspectRatio":
            self = .aspectRatio(try container.decode(AspectRatioLayerParams.self, forKey: .params))
        case "lut":
            self = .lut(try container.decode(LUTLayerParams.self, forKey: .params))
        case "shader":
            self = .shader(try container.decode(ShaderLayerParams.self, forKey: .params))
        case "gpuEffect":
            self = .gpuEffect(try container.decode(GPUEffectLayerParams.self, forKey: .params))
        case "adaptiveJPEG":
            self = .adaptiveJPEG(try container.decode(AdaptiveJPEGLayerParams.self, forKey: .params))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container,
                debugDescription: "Unknown layer type: \(type)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .border(let p):
            try container.encode("border", forKey: .type)
            try container.encode(p, forKey: .params)
        case .padding(let p):
            try container.encode("padding", forKey: .type)
            try container.encode(p, forKey: .params)
        case .canvas(let p):
            try container.encode("canvas", forKey: .type)
            try container.encode(p, forKey: .params)
        case .resize(let p):
            try container.encode("resize", forKey: .type)
            try container.encode(p, forKey: .params)
        case .overlay(let p):
            try container.encode("overlay", forKey: .type)
            try container.encode(p, forKey: .params)
        case .orientation(let p):
            try container.encode("orientation", forKey: .type)
            try container.encode(p, forKey: .params)
        case .caption(let p):
            try container.encode("caption", forKey: .type)
            try container.encode(p, forKey: .params)
        case .dither(let p):
            try container.encode("dither", forKey: .type)
            try container.encode(p, forKey: .params)
        case .aspectRatio(let p):
            try container.encode("aspectRatio", forKey: .type)
            try container.encode(p, forKey: .params)
        case .lut(let p):
            try container.encode("lut", forKey: .type)
            try container.encode(p, forKey: .params)
        case .shader(let p):
            try container.encode("shader", forKey: .type)
            try container.encode(p, forKey: .params)
        case .gpuEffect(let p):
            try container.encode("gpuEffect", forKey: .type)
            try container.encode(p, forKey: .params)
        case .adaptiveJPEG(let p):
            try container.encode("adaptiveJPEG", forKey: .type)
            try container.encode(p, forKey: .params)
        }
    }

    public static func defaultLayers() -> [CompositionLayer] {
        [
            .border(BorderLayerParams(thickness: .pixels(20), color: .white)),
            .padding(PaddingLayerParams(thickness: 150, fill: .color(.white))),
            .caption(CaptionLayerParams())
        ]
    }

}
