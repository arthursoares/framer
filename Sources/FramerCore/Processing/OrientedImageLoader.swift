import Foundation
import CoreGraphics
import ImageIO

/// Decodes user photos to **upright** pixels.
///
/// `CGImageSourceCreateImageAtIndex` returns raw sensor pixels and ignores the
/// EXIF/TIFF orientation tag. Phone photos are routinely stored rotated (90°
/// portrait shots) or mirrored (front-camera selfies, orientations 2/4/5/7)
/// with the tag telling viewers how to display them. Every user-photo decode
/// in Framer goes through this loader so preview, "original" view, export,
/// captions and aspect-ratio math all see the same upright image; user
/// rotation is applied afterwards. The exporter then writes orientation 1
/// (`MetadataWriter`), which is only correct because the pixels are baked here.
///
/// Full resolution is preserved — this deliberately does not use the
/// thumbnail API (which caps size).
public enum OrientedImageLoader {

    /// Decodes `url` at full resolution with its EXIF orientation applied.
    public static func loadUpright(from url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw FramerError.invalidImage(url)
        }
        let orientation = orientation(of: source)
        guard orientation != .up else { return image }
        return upright(image, orientation: orientation) ?? image
    }

    /// Reads the orientation tag (1–8) from an image source; `.up` when absent or invalid.
    ///
    /// `kCGImagePropertyOrientation` is the merged TIFF/EXIF/IPTC value ImageIO
    /// surfaces for JPEG, HEIC, PNG (eXIf) and TIFF alike.
    public static func orientation(of source: CGImageSource) -> CGImagePropertyOrientation {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return .up
        }
        var raw = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value
        if raw == nil,
           let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            raw = (tiff[kCGImagePropertyTIFFOrientation] as? NSNumber)?.uint32Value
        }
        return raw.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
    }

    /// Reads the orientation tag of the file at `url`; `.up` when unreadable.
    public static func orientation(of url: URL) -> CGImagePropertyOrientation {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return .up }
        return orientation(of: source)
    }

    /// Bakes `orientation` into the pixels of `image`. Returns `image` unchanged for `.up`.
    /// Output is canonical 8-bit premultipliedLast (never inherits the source
    /// bitmapInfo — see framer-debugging-playbook #3).
    public static func upright(_ image: CGImage, orientation: CGImagePropertyOrientation) -> CGImage? {
        guard orientation != .up else { return image }

        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let swapsAxes: Bool
        switch orientation {
        case .leftMirrored, .right, .rightMirrored, .left: swapsAxes = true
        default: swapsAxes = false
        }
        let outW = swapsAxes ? image.height : image.width
        let outH = swapsAxes ? image.width : image.height

        // Maps stored pixel coordinates to upright coordinates, both with a
        // top-left origin (the convention EXIF describes the tag in).
        let map: CGAffineTransform
        switch orientation {
        case .up:            map = .identity
        case .upMirrored:    map = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)   // flip horizontal
        case .down:          map = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)  // rotate 180
        case .downMirrored:  map = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)   // flip vertical
        case .leftMirrored:  map = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)    // transpose
        case .right:         map = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)   // rotate 90° CW
        case .rightMirrored: map = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)  // transverse
        case .left:          map = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)   // rotate 90° CCW
        }

        var space = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        if space.model != .rgb {
            // Gray/CMYK/etc. can't back a premultipliedLast context.
            space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }
        guard let ctx = CGContext(
            data: nil, width: outW, height: outH,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Work in top-left coordinates: flip the context, apply the mapping,
        // then flip back for CGContext.draw (which expects a bottom-left image).
        ctx.interpolationQuality = .none
        ctx.translateBy(x: 0, y: CGFloat(outH))
        ctx.scaleBy(x: 1, y: -1)
        ctx.concatenate(map)
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
