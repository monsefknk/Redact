import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import RedactKit

final class DetectorTests: XCTestCase {
    func kinds(_ line: String) -> [Kind] { Detectors.find(in: line).map(\.kind) }
    func texts(_ line: String) -> [String] { Detectors.find(in: line).map(\.text) }

    func testEmails() {
        XCTAssertEqual(texts("Reply to jane.doe+news@mail.example.co.uk today"), ["jane.doe+news@mail.example.co.uk"])
        XCTAssertEqual(kinds("no at sign here, or @handle only"), [])
    }

    func testCardNumbersNeedAValidLuhnChecksum() {
        XCTAssertEqual(texts("Visa 4242 4242 4242 4242 exp 12/29"), ["4242 4242 4242 4242"])
        XCTAssertEqual(kinds("Order 4242 4242 4242 4243"), [], "fails Luhn, so it's just a number")
        XCTAssertEqual(kinds("0000 0000 0000 0000"), [], "one repeated digit isn't a card")
        XCTAssertTrue(Detectors.luhn("378282246310005"))   // Amex test number
        XCTAssertFalse(Detectors.luhn("1234"))
    }

    func testIBANs() {
        XCTAssertTrue(Detectors.iban("GB82 WEST 1234 5698 7654 32"))
        XCTAssertTrue(Detectors.iban("DE89370400440532013000"))
        XCTAssertFalse(Detectors.iban("GB82 WEST 1234 5698 7654 33"))
        XCTAssertEqual(kinds("Pay to DE89 3704 0044 0532 0130 00 please"), [.iban])
    }

    func testKnownTokenPrefixes() {
        let samples = [
            "OPENAI_API_KEY=sk-proj-AbCdEfGhIjKlMnOpQrStUvWx12345",
            "stripe sk_live_51HxAbCdEfGhIjKlMn",
            "token ghp_aBcDeFgHiJkLmNoPqRsTuVwXyZ0123456789",
            "slack xoxb-1234567890-abcdefghij",
            "aws AKIAIOSFODNN7EXAMPLE",
            "jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U",
        ]
        for s in samples { XCTAssertEqual(kinds(s).first, .secret, s) }
    }

    func testLabelledPasswordsCoverOnlyTheValue() {
        XCTAssertEqual(texts("wifi password: correct-horse-battery"), ["correct-horse-battery"])
        XCTAssertEqual(texts("API_KEY=9fQz2LmXr7TbK4wPa8VnYc3H"), ["9fQz2LmXr7TbK4wPa8VnYc3H"], "the variable name stays readable")
        XCTAssertEqual(texts("https://api.example.com/v1?token=Zx81kQ2m&page=2").first, "Zx81kQ2m")
    }

    func testRandomLookingStringsButNotHashesOrWords() {
        XCTAssertEqual(kinds("session 9fQz2LmXr7TbK4wPa8VnYc3H"), [.secret])
        XCTAssertEqual(kinds("commit 3f786850e387550fdab836ed7e6dc881de23001b"), [], "a git SHA is public, not secret")
        XCTAssertEqual(kinds("internationalization_documentation"), [], "long, but just words")
        XCTAssertGreaterThan(Detectors.entropy("9fQz2LmXr7TbK4wPa8VnYc3H"), Detectors.entropy("aaaaaaaabbbbbbbb"))
    }

    func testIPAddresses() {
        XCTAssertEqual(texts("server 192.168.1.24:8080 up"), ["192.168.1.24"])
        XCTAssertEqual(kinds("version 300.1.2.3"), [])
        XCTAssertEqual(kinds("ipv6 2001:db8::8a2e:370:7334"), [.ip])
        XCTAssertEqual(kinds("meeting at 10:30:45"), [], "a time isn't an IPv6 address")
    }

    func testPhones() {
        XCTAssertEqual(kinds("Call +1 (415) 555-0132 after 5"), [.phone])
        XCTAssertEqual(kinds("Room 12"), [])
    }

    func testOverlapsKeepTheMostSpecific() {
        XCTAssertEqual(kinds("4242424242424242"), [.card], "a card number isn't also reported as a phone number")
    }

    func testMasking() {
        XCTAssertEqual(Detectors.masked("jane@example.com"), "ja•••om")
        XCTAssertEqual(Detectors.masked("abc"), "•••")
    }
}

final class ImageTests: XCTestCase {
    func blank(_ w: Int, _ h: Int, gray: CGFloat = 1) -> CGContext {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: gray, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx
    }

    /// Red channel of the pixel at (x, y), top-left origin.
    func red(_ image: CGImage, _ x: Int, _ y: Int) -> UInt8 {
        let ctx = blank(image.width, image.height)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return bytes[y * ctx.bytesPerRow + x * 4]
    }

    func testRedactFillsOnlyTheBoxes() throws {
        let image = blank(100, 80).makeImage()!
        let out = try XCTUnwrap(Renderer.redact(image, rects: [CGRect(x: 10, y: 5, width: 20, height: 10)]))
        XCTAssertEqual(red(out, 15, 8), 0, "inside the box: black")
        XCTAssertEqual(red(out, 15, 70), 255, "below it: untouched (checks the top-left origin)")
        XCTAssertEqual(red(out, 50, 8), 255)
    }

    func testExportStripsLocationAndExif() throws {
        // A JPEG that carries GPS coordinates and EXIF, like a photo straight from a phone.
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 48.8584, kCGImagePropertyGPSLongitude: 2.2945],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "secret trip"],
        ]
        CGImageDestinationAddImage(dest, blank(40, 40).makeImage()!, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let source = CGImageSourceCreateWithData(data, nil)!
        let before = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
        XCTAssertNotNil(before[kCGImagePropertyGPSDictionary], "the test image really has a location")

        let png = try XCTUnwrap(Renderer.png(CGImageSourceCreateImageAtIndex(source, 0, nil)!))
        let after = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(png as CFData, nil)!, 0, nil) as! [CFString: Any]
        XCTAssertNil(after[kCGImagePropertyGPSDictionary])
        // ImageIO always writes the image's own size and colour space; nothing from the original survives.
        let exif = after[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(exif[kCGImagePropertyExifUserComment])
        XCTAssertTrue(Set(exif.keys.map { $0 as String }).isSubset(of: ["ColorSpace", "PixelXDimension", "PixelYDimension"]))
    }

    func testPixelConversionFlipsAndPads() {
        let r = Scanner.pixels(CGRect(x: 0.5, y: 0.75, width: 0.25, height: 0.25), in: CGSize(width: 200, height: 100), pad: 2)
        XCTAssertEqual(r, CGRect(x: 98, y: 0, width: 54, height: 27), "top-left origin, padded, clipped to the image")
    }

    /// End to end: render a line of text, OCR it with Vision, and find the email's box.
    func testFindsAnEmailInARenderedImage() throws {
        let ctx = blank(900, 120)
        let font = CTFontCreateWithName("Helvetica" as CFString, 40, nil)
        let attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font,
                                                         .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Contact: jane.doe@example.com", attributes: attributes))
        ctx.textPosition = CGPoint(x: 20, y: 45)
        CTLineDraw(line, ctx)
        let findings = try Scanner.scan(ctx.makeImage()!, kinds: [.email])
        if findings.isEmpty { throw XCTSkip("Vision OCR returned nothing on this machine (some CI VMs)") }
        let email = try XCTUnwrap(findings.first { $0.kind == .email })
        XCTAssertEqual(email.text, "jane.doe@example.com")
        XCTAssertGreaterThan(email.rect.minX, 150, "the box starts after the “Contact:” label")
        XCTAssertTrue(CGRect(x: 0, y: 0, width: 900, height: 120).contains(email.rect))
    }
}
