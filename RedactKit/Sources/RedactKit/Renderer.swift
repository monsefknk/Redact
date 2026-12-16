import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Renderer {
    /// Draws solid boxes over `rects` (top-left pixel coordinates). Solid fill, never blur or pixelation:
    /// those can be partly reversed for text, which defeats the point.
    public static func redact(_ image: CGImage, rects: [CGRect], color: CGColor = CGColor(gray: 0, alpha: 1)) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(color)
        for r in rects {
            // CGContext's origin is bottom-left; ours is top-left.
            ctx.fill(CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height).integral)
        }
        return ctx.makeImage()
    }

    /// PNG bytes with no metadata at all: no EXIF, no GPS location, no camera or software tags.
    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}
