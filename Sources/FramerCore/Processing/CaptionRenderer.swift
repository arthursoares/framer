// Sources/FramerCore/Processing/CaptionRenderer.swift
import Foundation
import CoreGraphics
import CoreText

public enum CaptionRenderer {
    /// - Parameter geometryScale: working-image size / full-resolution size.
    ///   Absolute-pixel inputs (fixed font size, the auto-size 10px floor, and
    ///   the user x/y offsets) are multiplied by it so a downscaled preview
    ///   matches the export's proportions. 1 (default) is export behaviour.
    public static func renderCaption(
        on image: CGImage,
        params: CaptionLayerParams,
        exif: ExifData,
        sourceImage: CGImage? = nil,
        geometryScale: Double = 1
    ) throws -> CGImage {
        let scale = CGFloat(geometryScale)
        // Resolve caption text
        let text: String
        switch params.mode {
        case .none:
            return image
        case .custom(let s):
            text = s
        case .template(let t):
            text = exif.resolve(template: t)
        }

        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return image }

        guard let ctx = CGContext(data: nil,
                                  width: image.width,
                                  height: image.height,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw FramerError.invalidImage(URL(fileURLWithPath: ""))
        }

        // Draw base image
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        // Resolve font size
        let fontSize: CGFloat
        switch params.fontSize {
        case .fixed(let pts):
            // Never hand CoreText a sub-1pt size when scaling (size 0 selects
            // the default 12pt). At scale 1 the value passes through as-is.
            fontSize = scale == 1 ? CGFloat(pts) : max(CGFloat(pts) * scale, 1)
        case .auto:
            fontSize = max(CGFloat(min(image.width, image.height)) * 0.02, 10 * scale)
        }

        // Build attributed string using CoreText APIs (safe on background actors)
        var font: CTFont = CTFontCreateWithName(params.fontName as CFString, fontSize, nil)

        // Verify the font resolved to the requested family; fall back to system monospace if not
        let resolvedName = CTFontCopyPostScriptName(font) as String
        if resolvedName.lowercased() == "lastresort" || resolvedName.lowercased().hasPrefix(".") {
            font = CTFontCreateUIFontForLanguage(.userFixedPitch, fontSize, nil)
                ?? CTFontCreateWithName("Courier New" as CFString, fontSize, nil)
        }

        // Apply bold/italic traits — CTFontCreateCopyWithSymbolicTraits returns nil when the
        // face is not available, so fall back to the original font in that case.
        if params.fontStyle.contains(.bold) {
            font = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .boldTrait, .boldTrait) ?? font
        }
        if params.fontStyle.contains(.italic) {
            font = CTFontCreateCopyWithSymbolicTraits(font, 0, nil, .italicTrait, .italicTrait) ?? font
        }

        // NSAttributedString is toll-free bridged to CFAttributedString, making it
        // compatible with CTLineCreateWithAttributedString. NSAttributedString itself
        // is in Foundation, not AppKit — safe to use on any thread.
        // Resolve font color from mode
        let resolvedColor: CGColor
        switch params.fontColorMode {
        case .fixed(let c):
            resolvedColor = c.cgColor
        case .dominant(let satShift, let lightShift):
            let img = sourceImage ?? image
            let dominant = ColorExtractor.extractDominantColor(from: img)
            let adjusted = HSLColor(
                h: dominant.h,
                s: max(0, min(100, dominant.s + satShift)),
                l: max(0, min(100, dominant.l + lightShift))
            )
            resolvedColor = adjusted.cgColor
        case .dominantInverted(let satShift, let lightShift):
            let img = sourceImage ?? image
            let dominant = ColorExtractor.extractDominantColor(from: img)
            let inverted = HSLColor(
                h: dominant.h + 180 > 360 ? dominant.h - 180 : dominant.h + 180,
                s: max(0, min(100, dominant.s + satShift)),
                l: max(0, min(100, 100 - dominant.l + lightShift))
            )
            resolvedColor = inverted.cgColor
        }

        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): resolvedColor,
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)

        // Measure text
        let line = CTLineCreateWithAttributedString(attrStr as CFAttributedString)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading)

        // Position caption using CTLineGetPenOffsetForFlush for correct alignment
        let x: CGFloat
        let y: CGFloat
        let imageW = CGFloat(image.width)
        let imageH = CGFloat(image.height)
        // Small margin for left/right alignment (proportional to font size)
        let textMargin: CGFloat = fontSize * 0.4

        switch params.alignment {
        case .left:
            x = textMargin
        case .center:
            x = CTLineGetPenOffsetForFlush(line, 0.5, Double(imageW))
        case .right:
            x = CTLineGetPenOffsetForFlush(line, 1.0, Double(imageW)) - textMargin
        }

        switch params.position {
        case .bottom:
            y = fontSize * 1.5 + descent
        case .top:
            y = imageH - fontSize * 1.5
        }

        // Apply user offsets
        let finalX = x + CGFloat(params.offsetX) * scale
        let finalY = y + CGFloat(params.offsetY) * scale

        ctx.textPosition = CGPoint(x: finalX, y: finalY)
        CTLineDraw(line, ctx)

        guard let result = ctx.makeImage() else {
            throw FramerError.invalidImage(URL(fileURLWithPath: ""))
        }
        return result
    }
}
