import AppKit
import RedactKit
import SwiftUI

/// Command-line modes run before any window exists:
///   Redact -scan <image>              list what Redact would cover
///   Redact -redact <image> <out.png>  cover everything it finds and save a clean PNG
///   Redact -snapshot <folder>         render the README screenshots
@main @MainActor
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-scan"), i + 1 < args.count { exit(CLI.scan(args[i + 1])) }
        if let i = args.firstIndex(of: "-redact"), i + 2 < args.count { exit(CLI.redact(args[i + 1], to: args[i + 2])) }
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let delegate = SnapshotDelegate(folder: URL(fileURLWithPath: args[i + 1]))
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
            return
        }
        RedactApp.main()
    }
}

struct RedactApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Redact", id: "main") {
            ContentView(model: delegate.model)
        }
        .defaultSize(width: 1100, height: 720)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let model = Model()

    // ⌘V and ⌘C arrive through the standard Edit menu, so text fields (like the save panel's) keep their own.
    @objc func paste(_ sender: Any?) { model.paste() }
    @objc func copy(_ sender: Any?) { model.copy() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(copy(_:)) ? model.image != nil : true
    }

    /// Images dropped on the Dock icon or opened with "Open With → Redact".
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { model.load(url: url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor
final class SnapshotDelegate: NSObject, NSApplicationDelegate {
    let folder: URL
    init(folder: URL) { self.folder = folder }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Snapshots.write(to: folder)
        exit(0)
    }
}

enum CLI {
    static func load(_ path: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func scan(_ path: String) -> Int32 {
        guard let image = load(path) else { fputs("redact: can't read \(path)\n", stderr); return 1 }
        do {
            let found = try Scanner.scan(image).sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
            for f in found {
                let kind = f.kind.rawValue.padding(toLength: 7, withPad: " ", startingAt: 0)
                let text = f.text.isEmpty ? "—" : Detectors.masked(f.text)
                print("\(kind) \(text)  at \(Int(f.rect.minX)),\(Int(f.rect.minY)) size \(Int(f.rect.width))×\(Int(f.rect.height))")
            }
            print("\(found.count) area\(found.count == 1 ? "" : "s") to cover")
            return 0
        } catch {
            fputs("redact: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }

    static func redact(_ input: String, to output: String) -> Int32 {
        guard let image = load(input) else { fputs("redact: can't read \(input)\n", stderr); return 1 }
        let found = (try? Scanner.scan(image)) ?? []
        guard let out = Renderer.redact(image, rects: found.map(\.rect)), let png = Renderer.png(out) else {
            fputs("redact: couldn't render the image\n", stderr); return 1
        }
        do {
            try png.write(to: URL(fileURLWithPath: output))
            print("Covered \(found.count) area\(found.count == 1 ? "" : "s"), removed all metadata → \(output)")
            return 0
        } catch {
            fputs("redact: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}
