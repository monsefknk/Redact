import AppKit
import RedactKit
import SwiftUI

/// Renders the README screenshots from a made-up support email (every value in it is fake).
@MainActor
enum Snapshots {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let sample = image(of: SampleEmail(), scale: 2) else { return }
        save(sample, to: folder.appendingPathComponent("before.png"))

        var findings = (try? Scanner.scan(sample)) ?? []
        // Leave the company's own support address visible, to show a box you've clicked off.
        if let i = findings.firstIndex(where: { $0.text.hasPrefix("support@") }) { findings[i].enabled = false }
        print("found:", findings.map { "\($0.kind.rawValue) \($0.text)" })

        let model = Model()
        model.show(sample, findings: findings, name: "Support ticket")
        if let out = model.redacted() { save(out, to: folder.appendingPathComponent("after.png")) }
        for dark in [false, true] {
            let view = HStack(spacing: 0) {
                Canvas(model: model, image: sample).frame(width: 760)
                Divider()
                Sidebar(model: model).frame(width: 290)
            }
            .frame(height: 560)
            .background(Color(nsColor: .windowBackgroundColor))
            if let shot = image(of: view, scale: 2, dark: dark) {
                save(shot, to: folder.appendingPathComponent("redact-\(dark ? "dark" : "light").png"))
            }
        }
    }

    static func image(of view: some View, scale: CGFloat, dark: Bool = false) -> CGImage? {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    static func save(_ image: CGImage, to url: URL) {
        try? Renderer.png(image)?.write(to: url)
    }
}

/// A fake email with the kind of details people paste into bug reports. All values are examples.
struct SampleEmail: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Re: Can't sign in to the dashboard").font(.system(size: 17, weight: .semibold))
            Group {
                Text("From: Jane Appleseed <jane.appleseed@example.com>")
                Text("To: support@acme-cloud.example")
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
            Divider()
            Group {
                Text("Hi, I still can't sign in. Here are my details:")
                Text("Phone: +1 (415) 555-0132")
                Text("Card on file: 4242 4242 4242 4242")
                Text("Refund to: GB82 WEST 1234 5698 7654 32")
                Text("I'm on the office network, 192.168.1.24, and used:")
                Text("API_KEY=9fQz2LmXr7TbK4wPa8VnYc3H").font(.system(size: 13, design: .monospaced))
                Text("password: correct-horse-battery").font(.system(size: 13, design: .monospaced))
                Text("Thanks! Jane")
            }
            .font(.system(size: 13))
        }
        .foregroundStyle(.black)
        .padding(24)
        .frame(width: 560, alignment: .leading)
        .background(.white)
    }
}
