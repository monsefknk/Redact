import AppKit
import Observation
import RedactKit
import UniformTypeIdentifiers

/// Carries an image into and out of a background task. CGImage is immutable, but older SDKs don't mark it Sendable.
struct ImageBox: @unchecked Sendable { let image: CGImage }

@MainActor @Observable
final class Model {
    private(set) var image: CGImage?
    private(set) var name = "Screenshot"
    var findings: [Finding] = []
    private(set) var scanning = false
    var useWhite = false
    var message: String?

    var fill: CGColor { useWhite ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 0, alpha: 1) }
    var enabledCount: Int { findings.filter(\.enabled).count }

    // MARK: Loading

    func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url { load(url: url) }
    }

    func load(url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { message = "That file isn't an image Redact can read."; return }
        name = url.deletingPathExtension().lastPathComponent
        load(cg)
    }

    func paste() {
        let pb = NSPasteboard.general
        if let url = (pb.readObjects(forClasses: [NSURL.self]) as? [URL])?.first, url.isFileURL { load(url: url); return }
        guard let ns = NSImage(pasteboard: pb), let cg = ns.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            message = "There's no image on the clipboard."; return
        }
        name = "Pasted image"
        load(cg)
    }

    func load(_ cg: CGImage) {
        image = cg
        findings = []
        message = nil
        scanning = true
        let box = ImageBox(image: cg)
        Task.detached(priority: .userInitiated) {
            let found = (try? Scanner.scan(box.image)) ?? []
            await MainActor.run {
                // Ignore a result for an image that has since been replaced.
                guard self.image === box.image else { return }
                self.findings = found
                self.scanning = false
            }
        }
    }

    /// Shows an image with findings that were already computed (used for the README screenshots).
    func show(_ cg: CGImage, findings: [Finding], name: String) {
        image = cg
        self.findings = findings
        self.name = name
        scanning = false
    }

    func close() { image = nil; findings = []; scanning = false }

    // MARK: Editing

    func toggle(_ id: Finding.ID) {
        if let i = findings.firstIndex(where: { $0.id == id }) { findings[i].enabled.toggle() }
    }

    func setAll(_ kind: Kind, _ on: Bool) {
        for i in findings.indices where findings[i].kind == kind { findings[i].enabled = on }
    }

    func addBox(_ rect: CGRect) {
        guard rect.width >= 4, rect.height >= 4 else { return }
        findings.append(Finding(kind: .manual, rect: rect))
    }

    func remove(_ id: Finding.ID) { findings.removeAll { $0.id == id } }

    // MARK: Output (always solid boxes, never any metadata)

    func redacted() -> CGImage? {
        guard let image else { return nil }
        return Renderer.redact(image, rects: findings.filter(\.enabled).map(\.rect), color: fill)
    }

    func copy() {
        guard let out = redacted(), let png = Renderer.png(out) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        message = "Copied. \(enabledCount) area\(enabledCount == 1 ? "" : "s") covered, metadata removed."
    }

    func save() {
        guard let out = redacted(), let png = Renderer.png(out) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(name) (redacted).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png.write(to: url); message = "Saved \(url.lastPathComponent)." }
        catch { message = "Couldn't save: \(error.localizedDescription)" }
    }
}
