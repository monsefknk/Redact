import RedactKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: Model
    @State private var dropTargeted = false

    var body: some View {
        Group {
            if let image = model.image {
                HSplitView {
                    Canvas(model: model, image: image).frame(minWidth: 480)
                    Sidebar(model: model).frame(minWidth: 250, idealWidth: 280, maxWidth: 340)
                }
            } else {
                DropZone(targeted: dropTargeted, open: model.open, paste: model.paste)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
            guard let p = providers.first else { return false }
            if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in model.load(url: url) } }
                }
            } else {
                p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data, let src = CGImageSourceCreateWithData(data as CFData, nil),
                        let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
                    else { return }
                    let box = ImageBox(image: cg)
                    Task { @MainActor in model.load(box.image) }
                }
            }
            return true
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Open…", systemImage: "folder", action: model.open).keyboardShortcut("o")
                Button("Paste", systemImage: "doc.on.clipboard", action: model.paste).help(
                    "Paste an image (⌘V)")
                if model.image != nil {
                    Picker("Box colour", selection: $model.useWhite) {
                        Text("Black").tag(false)
                        Text("White").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .help("Boxes are always solid: blur and pixelation can be reversed")
                    Button("Copy", systemImage: "doc.on.doc", action: model.copy).help(
                        "Copy the redacted image (⌘C)")
                    Button("Save…", systemImage: "square.and.arrow.down", action: model.save)
                        .keyboardShortcut("s")
                }
            }
        }
        .navigationTitle(model.image == nil ? "Redact" : model.name)
    }
}

struct DropZone: View {
    var targeted: Bool
    var open: () -> Void
    var paste: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "eye.slash.fill").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Drop a screenshot").font(.title2.weight(.semibold))
            Text(
                "Redact finds emails, phone numbers, keys, card numbers, IBANs, IP addresses and faces,\nand covers them with solid boxes. Everything happens on this Mac."
            )
            .multilineTextAlignment(.center).foregroundStyle(.secondary)
            HStack {
                Button("Open…", action: open)
                Button("Paste ⌘V", action: paste)
            }
            .controlSize(.large)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(targeted ? Color.accentColor : Color.secondary.opacity(0.4))
                .padding(24))
    }
}

/// The image, scaled to fit, with every finding drawn on top. Click a box to toggle it; drag to add one.
struct Canvas: View {
    @Bindable var model: Model
    var image: CGImage
    @State private var drag: CGRect?

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let size = CGSize(width: image.width, height: image.height)
                let scale = min(geo.size.width / size.width, geo.size.height / size.height, 1)
                let shown = CGSize(width: size.width * scale, height: size.height * scale)
                let origin = CGPoint(
                    x: (geo.size.width - shown.width) / 2, y: (geo.size.height - shown.height) / 2)
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1).resizable().frame(
                        width: shown.width, height: shown.height)
                    ForEach(model.findings) { f in
                        let r = CGRect(
                            x: f.rect.minX * scale, y: f.rect.minY * scale, width: f.rect.width * scale,
                            height: f.rect.height * scale)
                        box(f).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                            .onTapGesture { model.toggle(f.id) }
                            .help(f.kind.label + (f.enabled ? " (click to show)" : " (click to cover)"))
                    }
                    if let d = drag {
                        Rectangle().strokeBorder(
                            Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3])
                        )
                        .frame(width: d.width, height: d.height).offset(x: d.minX, y: d.minY)
                    }
                }
                .frame(width: shown.width, height: shown.height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { v in drag = CGRect(p1: v.startLocation, p2: v.location) }
                        .onEnded { v in
                            let r = CGRect(p1: v.startLocation, p2: v.location)
                            model.addBox(
                                CGRect(
                                    x: r.minX / scale, y: r.minY / scale, width: r.width / scale,
                                    height: r.height / scale))
                            drag = nil
                        }
                )
                .offset(x: origin.x, y: origin.y)
            }
            status
        }
        .padding(16)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    @ViewBuilder private func box(_ f: Finding) -> some View {
        if f.enabled {
            Rectangle().fill(Color(cgColor: model.fill)).overlay(
                Rectangle().strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1))
        } else {
            Rectangle().strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .background(Color.orange.opacity(0.08))
        }
    }

    private var status: some View {
        Group {
            if model.scanning {
                Label("Looking for sensitive text…", systemImage: "text.viewfinder")
            } else if let m = model.message {
                Label(m, systemImage: "checkmark.circle")
            } else {
                Label(
                    "\(model.enabledCount) of \(model.findings.count) covered · drag to add a box",
                    systemImage: "eye.slash")
            }
        }
        .font(.callout).padding(.horizontal, 12).padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
    }
}

struct Sidebar: View {
    @Bindable var model: Model

    var body: some View {
        let kinds = Kind.allCases.filter { k in model.findings.contains { $0.kind == k } }
        List {
            if kinds.isEmpty && !model.scanning {
                Text("Nothing sensitive found. Drag on the image to cover something by hand.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(kinds, id: \.self) { kind in
                let items = model.findings.filter { $0.kind == kind }
                Section {
                    ForEach(items) { f in
                        HStack {
                            Toggle(isOn: Binding(get: { f.enabled }, set: { _ in model.toggle(f.id) })) {
                                Text(f.text.isEmpty ? (kind == .face ? "Face" : "Box") : Detectors.masked(f.text))
                                    .font(.system(.body, design: .monospaced))
                            }
                            if kind == .manual {
                                Spacer()
                                Button {
                                    model.remove(f.id)
                                } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(.borderless)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(kind.label)
                        Spacer()
                        Button(items.allSatisfy(\.enabled) ? "Show all" : "Cover all") {
                            model.setAll(kind, !items.allSatisfy(\.enabled))
                        }
                        .buttonStyle(.borderless).font(.caption)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}

extension CGRect {
    init(p1: CGPoint, p2: CGPoint) {
        self.init(
            x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p1.x - p2.x), height: abs(p1.y - p2.y))
    }
}
