import CoreGraphics
import Foundation
import Vision

/// One area to cover, in image pixels with a top-left origin.
public struct Finding: Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: Kind
    public var rect: CGRect
    /// The text found there (empty for faces and hand-drawn boxes).
    public var text: String
    public var enabled = true

    public init(kind: Kind, rect: CGRect, text: String = "", enabled: Bool = true) {
        self.kind = kind
        self.rect = rect
        self.text = text
        self.enabled = enabled
    }
}

/// Runs on-device OCR and face detection with Vision, then the text detectors on every recognised line.
/// Nothing leaves the Mac.
public enum Scanner {
    public static func scan(_ image: CGImage, kinds: Set<Kind> = Set(Kind.allCases)) throws -> [Finding] {
        let size = CGSize(width: image.width, height: image.height)
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.usesLanguageCorrection = false        // keys and emails aren't words; correction would "fix" them
        let faces = VNDetectFaceRectanglesRequest()
        try VNImageRequestHandler(cgImage: image).perform(kinds.contains(.face) ? [text, faces] : [text])

        var out: [Finding] = []
        for observation in text.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            for m in Detectors.find(in: candidate.string, kinds: kinds) {
                guard let box = try? candidate.boundingBox(for: m.range)?.boundingBox else { continue }
                out.append(Finding(kind: m.kind, rect: pixels(box, in: size, pad: 3), text: m.text))
            }
        }
        for face in faces.results ?? [] {
            out.append(Finding(kind: .face, rect: pixels(face.boundingBox, in: size, pad: 6)))
        }
        return out
    }

    /// Vision's normalised, bottom-left rectangle → padded pixel rectangle with a top-left origin.
    public static func pixels(_ r: CGRect, in size: CGSize, pad: CGFloat) -> CGRect {
        CGRect(x: r.minX * size.width, y: (1 - r.maxY) * size.height, width: r.width * size.width, height: r.height * size.height)
            .insetBy(dx: -pad, dy: -pad)
            .intersection(CGRect(origin: .zero, size: size))
    }
}
