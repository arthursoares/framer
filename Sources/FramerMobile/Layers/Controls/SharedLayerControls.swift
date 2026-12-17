import SwiftUI
import ImageIO
import FramerCore

/// Mobile blend-mode + opacity picker used by every visual adjustment
/// layer's inspector. Mirrors `BlendModeControls` on the desktop.
struct MobileBlendModeControls: View {
    @Binding var blendMode: LayerBlendMode
    @Binding var opacity: Double

    var body: some View {
        ControlRow(label: "Blend") {
            Picker("", selection: $blendMode) {
                ForEach(LayerBlendMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.menu)
        }
        ControlRow(label: "Opacity (\(Int((opacity * 100).rounded()))%)") {
            Slider(value: $opacity, in: 0...1, step: 0.01)
        }
    }
}


// MARK: - Shared Helpers

struct ControlRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(AppFont.controlLabel)
                .foregroundStyle(Color.text2)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
    }
}

struct SliderRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit: String = ""
    /// Snap increment — mirrors the desktop sidebar's 0.05 step so both
    /// platforms store the same precision. nil = continuous.
    var step: Double? = nil
    /// Double-tapping the row resets to this value (the parameter's
    /// canonical default from GPUEffectKind.defaultParameters()).
    var resetValue: Double? = nil

    /// Narrow ranges (0...1, 0.2...2, …) are fractional parameters — an
    /// integer readout would render every value as "0" or "1". Wide ranges
    /// (angles, counts, sizes) read better as whole numbers.
    private var formattedValue: String {
        if range.upperBound - range.lowerBound <= 10 {
            return String(format: "%.2f", value)
        }
        return "\(Int(value))"
    }

    var body: some View {
        ControlRow(label: label) {
            HStack {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
                Text("\(formattedValue)\(unit)")
                    .font(AppFont.mono(12))
                    .foregroundStyle(Color.text1)
                    .frame(width: 50, alignment: .trailing)
            }
        }
        .onTapGesture(count: 2) {
            if let resetValue {
                value = min(range.upperBound, max(range.lowerBound, resetValue))
            }
        }
    }
}


// MARK: - Dimension input (Canvas, Resize, Aspect Ratio)

/// Validation for typed pixel/ratio values. Only valid values reach the config,
/// so a typo like "0" or "99999999" can never produce an empty or enormous export.
enum DimensionInput {
    /// Largest accepted width or height in pixels. 12 000 px (a 144 MP long
    /// edge is already beyond any phone camera) keeps a typo from asking the
    /// renderer for a canvas that cannot be allocated.
    static let maxPixels = 12_000
    static let pixelRange = 1...maxPixels

    /// Largest output a render may produce, in pixels (50 MP). One RGBA buffer
    /// costs 4 bytes per pixel (200 MB at the limit) and a layer stack holds
    /// several of them at once, so a per-side limit alone still lets
    /// 12 000 × 12 000 (576 MB per buffer) get the app killed for memory.
    static let maxOutputPixels = 50_000_000

    /// A photo already larger than the budget (48 MP phone cameras with a frame
    /// added come to ~58 MP) may grow by this factor for border/padding, so
    /// existing exports keep working while a typo cannot multiply the size.
    static let frameGrowthAllowance = 1.25
    /// Largest accepted side of a custom aspect ratio such as 16:9.
    static let maxRatioTerm = 100
    static let ratioRange = 1...maxRatioTerm

    enum Result: Equatable {
        case valid(Int)
        /// Nothing typed yet; keep the last valid value without nagging.
        case empty
        case invalid(message: String)

        var value: Int? {
            if case .valid(let value) = self { return value }
            return nil
        }
    }

    /// `pairedValue` is the other side of a width × height pair; when given, the
    /// product must stay within `maxOutputPixels`.
    static func validate(
        _ text: String,
        range: ClosedRange<Int> = pixelRange,
        unit: String = "px",
        pairedValue: Int? = nil
    ) -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let suffix = unit.isEmpty ? "" : " \(unit)"
        guard let value = Int(trimmed) else {
            return .invalid(message: "Enter a whole number.")
        }
        if value < range.lowerBound {
            return .invalid(message: "Must be at least \(range.lowerBound)\(suffix).")
        }
        if value > range.upperBound {
            return .invalid(message: "Must be \(range.upperBound)\(suffix) or less.")
        }
        if let pairedValue, value * pairedValue > maxOutputPixels {
            return .invalid(message: "Width × height can be at most \(maxOutputPixels / 1_000_000) megapixels.")
        }
        return .valid(value)
    }
}

/// Refuses renders whose output would be too large to hold in memory. This
/// covers configs that never went through the size fields (presets, imports).
enum OutputBudget {
    /// The largest intermediate or final image the stack would produce, in pixels.
    static func peakPixels(sourcePixels: CGSize, rotation: Int, layers: [CompositionLayer]) -> Int {
        var size = sourcePixels
        if ((rotation % 360) + 360) % 180 != 0 {
            size = CGSize(width: size.height, height: size.width)
        }
        var peak = 0
        for count in 1...max(1, layers.count) {
            let result = BorderRenderer.outputSize(for: Array(layers.prefix(count)), inputSize: size)
            peak = max(peak, Int(result.width) * Int(result.height))
        }
        return peak
    }

    /// The most pixels an export of a photo this large may produce.
    static func allowedPixels(sourcePixels: CGSize) -> Int {
        let grown = Int((sourcePixels.width * sourcePixels.height * DimensionInput.frameGrowthAllowance).rounded())
        return max(DimensionInput.maxOutputPixels, grown)
    }

    /// A short user-facing reason if exporting would exceed the budget.
    static func refusalReason(sourcePixels: CGSize, rotation: Int, layers: [CompositionLayer]) -> String? {
        let peak = peakPixels(sourcePixels: sourcePixels, rotation: rotation, layers: layers)
        guard peak > allowedPixels(sourcePixels: sourcePixels) else { return nil }
        return "Output would be too large (\(peak / 1_000_000) megapixels)."
    }

    /// Reads the photo's header and checks the config against the budget.
    /// Returns nil when fine or when the size can't be determined.
    static func refusalReason(for url: URL, config: ProcessingConfig, rotation: Int) -> String? {
        guard let layers = config.layers, !layers.isEmpty,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        var size = CGSize(width: width, height: height)
        if (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1) {
            size = CGSize(width: size.height, height: size.width)
        }
        return refusalReason(sourcePixels: size, rotation: rotation, layers: layers)
    }
}

/// A whole-number field that edits a config value only while the text is valid.
/// Invalid text stays local with an inline message and the last valid value
/// remains in the config; leaving the field restores the valid value.
struct DimensionField: View {
    let label: String
    let value: Int
    var range: ClosedRange<Int> = DimensionInput.pixelRange
    var unit: String = "px"
    /// The other side of a width × height pair, checked against the output budget.
    var pairedValue: Int?
    let onCommit: (Int) -> Void

    @State private var text = ""
    @State private var message: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        ControlRow(label: label) {
            VStack(alignment: .leading, spacing: 4) {
                TextField("", text: $text)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .monospacedDigit()
                    .focused($isFocused)
                    .accessibilityLabel(label)
                    .onChange(of: text) { _, newText in
                        switch DimensionInput.validate(newText, range: range, unit: unit, pairedValue: pairedValue) {
                        case .valid(let number):
                            message = nil
                            if number != value { onCommit(number) }
                        case .empty:
                            message = nil
                        case .invalid(let problem):
                            message = problem
                        }
                    }
                if let message {
                    Text(message)
                        .font(AppFont.body(11))
                        .foregroundStyle(Color.error)
                        .accessibilityLabel("\(label): \(message)")
                }
            }
        }
        .onAppear { text = String(value) }
        .onChange(of: value) { _, newValue in
            // A preset button or undo changed the value from outside.
            if DimensionInput.validate(text, range: range, unit: unit, pairedValue: pairedValue).value != newValue {
                text = String(newValue)
                message = nil
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                text = String(value)
                message = nil
            }
        }
    }
}

enum KeyboardDismissal {
    /// Ends editing in whichever field has the keyboard (the number pad has no Return key).
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
    }
}

// MARK: - Fill Picker (shared)

struct FillPicker: View {
    var fill: LayerFill
    var onChange: (LayerFill) -> Void

    var body: some View {
        ControlRow(label: "Fill") {
            Picker("", selection: Binding(
                get: {
                    switch fill {
                    case .color: return 0
                    case .dominantColor: return 1
                    case .gradientLinear: return 2
                    case .gradientRadial: return 3
                    }
                },
                set: { idx in
                    let existing = fill.gradientParams ?? GradientParams()
                    switch idx {
                    case 0: onChange(.color(.white))
                    case 1: onChange(.dominantColor(existing))
                    case 2: onChange(.gradientLinear(existing))
                    case 3: onChange(.gradientRadial(existing))
                    default: break
                    }
                }
            )) {
                Text("Solid").tag(0)
                Text("Dominant").tag(1)
                Text("Linear").tag(2)
                Text("Radial").tag(3)
            }
            .pickerStyle(.segmented)
        }

        if case .color(let c) = fill {
            ControlRow(label: "Color") {
                ColorPicker("", selection: Binding(
                    get: { Color(cgColor: c.cgColor) },
                    set: { newColor in
                        guard let hex = newColor.hexString, let codable = try? CodableColor(hex: hex) else { return }
                        onChange(.color(codable))
                    }
                ))
                .labelsHidden()
                .accessibilityLabel("Fill Color")
            }
        }

        if let params = fill.gradientParams {
            ControlRow(label: "Saturation") {
                HStack {
                    Slider(value: Binding(
                        get: { params.saturationShift },
                        set: { val in
                            let newParams = GradientParams(saturationShift: val, lightnessShift: params.lightnessShift)
                            switch fill {
                            case .dominantColor: onChange(.dominantColor(newParams))
                            case .gradientLinear: onChange(.gradientLinear(newParams))
                            case .gradientRadial: onChange(.gradientRadial(newParams))
                            default: break
                            }
                        }
                    ), in: -50...50)
                    Text("\(Int(params.saturationShift))")
                        .font(AppFont.mono(12))
                        .frame(width: 40, alignment: .trailing)
                }
            }

            ControlRow(label: "Brightness") {
                HStack {
                    Slider(value: Binding(
                        get: { params.lightnessShift },
                        set: { val in
                            let newParams = GradientParams(saturationShift: params.saturationShift, lightnessShift: val)
                            switch fill {
                            case .dominantColor: onChange(.dominantColor(newParams))
                            case .gradientLinear: onChange(.gradientLinear(newParams))
                            case .gradientRadial: onChange(.gradientRadial(newParams))
                            default: break
                            }
                        }
                    ), in: -50...50)
                    Text("\(Int(params.lightnessShift))")
                        .font(AppFont.mono(12))
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
    }
}


// MARK: - Saved palettes row

/// "Saved" palettes row: apply a stored user palette, save the current
/// colours under a name, or delete stored palettes. Backed by
/// UserPaletteStore — the same file the desktop UserPaletteMenu reads, so
/// palettes are shared across editors (and across devices if the container
/// syncs). Used by the Dither palette editor and the GPU-effect palette
/// colour mode above.
struct MobileUserPaletteRow: View {
    var currentColors: [CodableColor]
    var onApply: ([CodableColor]) -> Void

    @State private var palettes: [UserPalette] = []
    @State private var showingSavePrompt = false
    @State private var saveName = ""
    @State private var paletteError: String?
    @State private var showingPaletteError = false

    private let store = UserPaletteStore()

    var body: some View {
        ControlRow(label: "Saved") {
            Menu {
                if palettes.isEmpty {
                    Text("No Saved Palettes")
                } else {
                    ForEach(palettes) { palette in
                        Button(palette.name) { onApply(palette.colors) }
                    }
                }
                Divider()
                Button("Save Current Palette…") {
                    saveName = ""
                    showingSavePrompt = true
                }
                if !palettes.isEmpty {
                    Menu("Delete Palette") {
                        ForEach(palettes) { palette in
                            Button(palette.name, role: .destructive) {
                                do {
                                    try store.delete(id: palette.id)
                                    reload()
                                } catch {
                                    report(error)
                                }
                            }
                        }
                    }
                }
            } label: {
                Label("Saved Palettes", systemImage: "swatchpalette")
            }
        }
        .onAppear(perform: reload)
        .alert("Save Palette", isPresented: $showingSavePrompt) {
            TextField("Name", text: $saveName)
            Button("Save") {
                let trimmed = saveName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                do {
                    try store.save(UserPalette(name: trimmed, colors: currentColors))
                    reload()
                } catch {
                    report(error)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the current \(currentColors.count) colours for reuse in any palette editor.")
        }
        .alert("Saved Palettes Unavailable", isPresented: $showingPaletteError) {
            Button("OK") { }
        } message: {
            Text(paletteError ?? "Check the saved palettes file and try again.")
        }
    }

    private func reload() {
        do {
            palettes = try store.list()
        } catch {
            palettes = []
            report(error)
        }
    }

    private func report(_ error: Error) {
        paletteError = "Framer couldn’t read or update saved palettes. \(error.localizedDescription)"
        showingPaletteError = true
    }
}
