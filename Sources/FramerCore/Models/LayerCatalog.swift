import Foundation

// MARK: - LayerCatalogGroup

/// Submenu grouping for the "Add Layer" menu, in display order.
public enum LayerCatalogGroup: String, CaseIterable, Identifiable, Sendable {
    case frameAndSize
    case text
    case texture
    case color
    case stylize
    case effects
    case export

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .frameAndSize: return "Frame & Size"
        case .text: return "Text"
        case .texture: return "Texture"
        case .color: return "Color"
        case .stylize: return "Stylize"
        case .effects: return "Effects"
        case .export: return "Export"
        }
    }

    /// SF Symbol for the submenu itself.
    public var systemImage: String {
        switch self {
        case .frameAndSize: return "crop"
        case .text: return "textformat.size"
        case .texture: return "square.grid.3x3.topleft.filled"
        case .color: return "paintpalette"
        case .stylize: return "wand.and.stars"
        case .effects: return "bolt"
        case .export: return "square.and.arrow.up"
        }
    }
}

// MARK: - LayerCatalogEntry

/// One "Add Layer" menu entry: what to call it, how to group and describe it,
/// and how to build the default `CompositionLayer` it adds.
public struct LayerCatalogEntry: Identifiable, Sendable {
    /// Stable identifier, e.g. `border`, `overlay.dust`, `shader.crt`,
    /// `gpu.vhs`. Matches `LayerCatalog.entryID(for:)`.
    public let id: String
    public let group: LayerCatalogGroup
    public let title: String
    /// SF Symbol — always the same symbol the layer row shows
    /// (`CompositionLayer.iconName`), so the menu and the list agree.
    public let systemImage: String
    /// One-line, plain-language description of what the layer does.
    public let summary: String
    private let factory: @Sendable () -> CompositionLayer

    fileprivate init(
        id: String,
        group: LayerCatalogGroup,
        title: String,
        summary: String,
        factory: @escaping @Sendable () -> CompositionLayer
    ) {
        self.id = id
        self.group = group
        self.title = title
        self.summary = summary
        self.systemImage = factory().iconName
        self.factory = factory
    }

    /// A fresh layer (new UUID) with default parameters.
    public func makeLayer() -> CompositionLayer { factory() }
}

// MARK: - LayerCatalog

/// Single source of truth for the "Add Layer" menus on macOS and iOS.
///
/// Every user-facing layer kind appears exactly once. Underlying enum cases
/// are never removed (presets / YAML keep decoding); an entry is merely
/// absent from the menu when a better-tuned canonical path exists.
public enum LayerCatalog {
    /// `GPUEffectKind`s that are user-facing in the *effect picker*
    /// (`GPUEffectKind.userFacingCases`) but deliberately omitted from the
    /// add menu because the same effect is already offered as a `.shader`
    /// layer.
    ///
    /// Pixel Sort: the `.shader` style and the `.gpuEffect` kind dispatch to
    /// the same `PixelSort.metal`, but the shader layer is the superset — it
    /// exposes diagonal direction, Kim-Asendorf span modes, span length and
    /// reverse; the bucket variant hardcodes `spanMode` to luminance and has
    /// no span or diagonal control. Same precedent as `.ascii` / `.halftone`
    /// (see `GPUEffectKind.userFacingCases`). Existing `.gpuEffect` pixel-sort
    /// layers in presets still render and edit as before.
    public static let hiddenGPUEffectKinds: Set<GPUEffectKind> = [.pixelSort]

    /// All menu entries, grouped in `LayerCatalogGroup` order.
    public static let entries: [LayerCatalogEntry] = LayerCatalogGroup.allCases.flatMap { group in
        unsortedEntries.filter { $0.group == group }
    }

    public static func entries(in group: LayerCatalogGroup) -> [LayerCatalogEntry] {
        entries.filter { $0.group == group }
    }

    /// Non-empty groups paired with their entries, in display order.
    public static var groupedEntries: [(group: LayerCatalogGroup, entries: [LayerCatalogEntry])] {
        LayerCatalogGroup.allCases.compactMap { group in
            let items = entries(in: group)
            return items.isEmpty ? nil : (group, items)
        }
    }

    /// The catalogue entry id that would have created `layer`.
    public static func entryID(for layer: CompositionLayer) -> String {
        switch layer {
        case .border: return "border"
        case .padding: return "padding"
        case .canvas: return "canvas"
        case .resize: return "resize"
        case .orientation: return "orientation"
        case .caption: return "caption"
        case .dither: return "dither"
        case .aspectRatio: return "aspectRatio"
        case .lut: return "lut"
        case .overlay(let p): return "overlay.\(p.kind.rawValue)"
        case .shader(let p): return "shader.\(p.style.rawValue)"
        case .gpuEffect(let p): return "gpu.\(p.kind.rawValue)"
        case .adaptiveJPEG: return "adaptiveJPEG"
        }
    }

    /// The entry matching an existing layer, or nil for layers that are not
    /// offered in the menu (e.g. a legacy `.gpuEffect` pixel sort).
    public static func entry(for layer: CompositionLayer) -> LayerCatalogEntry? {
        let id = entryID(for: layer)
        return entries.first { $0.id == id }
    }

    // MARK: Definitions

    private static func core(
        _ id: String,
        _ group: LayerCatalogGroup,
        _ title: String,
        _ summary: String,
        _ factory: @escaping @Sendable () -> CompositionLayer
    ) -> LayerCatalogEntry {
        LayerCatalogEntry(id: id, group: group, title: title, summary: summary, factory: factory)
    }

    private static func shader(
        _ style: ShaderStyle,
        _ group: LayerCatalogGroup,
        _ summary: String
    ) -> LayerCatalogEntry {
        LayerCatalogEntry(
            id: "shader.\(style.rawValue)", group: group, title: style.label, summary: summary,
            factory: { style.makeDefaultLayer() }
        )
    }

    private static func gpu(
        _ kind: GPUEffectKind,
        _ group: LayerCatalogGroup,
        _ summary: String
    ) -> LayerCatalogEntry {
        LayerCatalogEntry(
            id: "gpu.\(kind.rawValue)", group: group, title: kind.label, summary: summary,
            factory: { kind.makeDefaultLayer() }
        )
    }

    private static func overlay(
        _ kind: OverlayKind,
        _ group: LayerCatalogGroup,
        title: String,
        _ summary: String
    ) -> LayerCatalogEntry {
        LayerCatalogEntry(
            id: "overlay.\(kind.rawValue)", group: group, title: title, summary: summary,
            factory: { .overlay(OverlayLayerParams(kind: kind)) }
        )
    }

    private static var unsortedEntries: [LayerCatalogEntry] {
        [
            // Frame & Size
            core("aspectRatio", .frameAndSize, "Aspect Ratio", "Crop to a target ratio such as 4:5 or 16:9.") {
                .aspectRatio(AspectRatioLayerParams())
            },
            core("border", .frameAndSize, "Border", "Add a border of a set thickness around the image.") {
                .border(BorderLayerParams())
            },
            shader(.roughBorder, .frameAndSize, "Hand-printed darkroom border with rough, uneven edges."),
            core("padding", .frameAndSize, "Padding", "Add extra space around the image, filled with a colour.") {
                .padding(PaddingLayerParams())
            },
            core("canvas", .frameAndSize, "Canvas", "Place the image on a canvas of a fixed pixel size.") {
                .canvas(CanvasLayerParams())
            },
            core("resize", .frameAndSize, "Resize", "Scale the image down to a maximum width and height.") {
                .resize(ResizeLayerParams())
            },
            core("orientation", .frameAndSize, "Orientation", "Rotate the image to landscape or portrait.") {
                .orientation(OrientationLayerParams())
            },
            overlay(.frame, .frameAndSize, title: "Frame Overlay", "Lay a photographic frame texture over the edges."),

            // Text
            core("caption", .text, "Caption", "Add text from the photo's EXIF data or your own words.") {
                .caption(CaptionLayerParams())
            },

            // Texture
            overlay(.dust, .texture, title: "Dust & Scratches", "Overlay film dust and scratches."),
            overlay(.lightLeak, .texture, title: "Light Leak", "Overlay warm light-leak flares."),
            overlay(.wetPlate, .texture, title: "Wet Plate", "Overlay a tintype-style wet-plate texture."),
            shader(.filmGrain, .texture, "Add photographic film grain."),

            // Color
            core("lut", .color, "LUT", "Apply a .cube colour look-up table.") {
                .lut(LUTLayerParams())
            },
            shader(.bwFilm, .color, "Convert to black and white with film-style tones."),
            shader(.crimewave, .color, "High-contrast neon look with boosted colour."),
            shader(.narc, .color, "Cool, crushed-shadow, high-contrast look."),
            shader(.shiba, .color, "Warm, soft, slightly saturated look."),
            shader(.distantPast, .color, "Faded, watercolour-like palette with a vignette."),

            // Stylize
            core("dither", .stylize, "Dither", "Reduce tones with ordered or error-diffusion dithering.") {
                .dither(DitherLayerParams())
            },
            shader(.ascii, .stylize, "Redraw the image out of text characters."),
            shader(.halftone, .stylize, "Print-style halftone dots."),
            shader(.kuwahara, .stylize, "Painterly smoothing that keeps edges sharp."),
            gpu(.dots, .stylize, "Render the image as a grid of dots."),
            gpu(.blockify, .stylize, "Pixelate the image into solid blocks."),
            gpu(.matrixRain, .stylize, "Falling green glyphs, like digital rain."),
            gpu(.threshold, .stylize, "Reduce to black and white at a brightness cutoff."),
            gpu(.crosshatch, .stylize, "Pen-style cross-hatched shading."),

            // Effects
            shader(.pixelSort, .effects, "Smear pixels along rows or columns into streaks."),
            gpu(.vhs, .effects, "Analog tape wobble, colour bleed and scanlines."),
            shader(.crt, .effects, "Scanlines and glow of an old CRT screen."),
            gpu(.edgeDetection, .effects, "Outline the edges in the image as lines."),
            gpu(.contour, .effects, "Contour lines that follow brightness, like a map."),
            gpu(.waveLines, .effects, "Wavy lines driven by brightness."),
            gpu(.noiseField, .effects, "Organic, noise-driven texture field."),
            gpu(.voronoi, .effects, "Mosaic of irregular cells."),

            // Export
            core("adaptiveJPEG", .export, "Adaptive JPEG", "Optimizes JPEG compression on export without changing the preview.") {
                .adaptiveJPEG(AdaptiveJPEGLayerParams())
            },
        ]
    }
}
