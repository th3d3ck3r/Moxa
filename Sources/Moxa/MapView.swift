import SwiftUI
import AppKit

// MARK: - Tree model

final class FileNode: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let url: URL
    let isDir: Bool
    let ext: String
    var size: Int64 = 0
    var fileCount = 0
    var children: [FileNode] = []
    weak var parent: FileNode?

    init(name: String, url: URL, isDir: Bool) {
        self.name = name
        self.url = url
        self.isDir = isDir
        self.ext = isDir ? "" : (url.pathExtension.isEmpty ? "(none)" : url.pathExtension.lowercased())
    }

    static func == (a: FileNode, b: FileNode) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}

enum TreeScanner {
    static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
    /// Paths that would double-count or loop when scanning from "/".
    static let skip: Set<String> = ["/Volumes", "/System/Volumes", "/dev", "/private/var/vm"]

    static func scan(_ url: URL, progress: @escaping (Int) -> Void) -> FileNode {
        let root = FileNode(name: url.path == "/" ? "Macintosh HD" : url.lastPathComponent, url: url, isDir: true)
        var count = 0
        let keySet = Set(keys)

        func walk(_ node: FileNode) {
            if Task.isCancelled { return }
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: node.url, includingPropertiesForKeys: keys, options: []) else { return }
            for item in items {
                if skip.contains(item.path) { continue }
                let v = try? item.resourceValues(forKeys: keySet)
                if v?.isSymbolicLink == true { continue }
                let isDir = v?.isDirectory == true
                let child = FileNode(name: item.lastPathComponent, url: item, isDir: isDir)
                child.parent = node
                if isDir {
                    walk(child)
                } else {
                    child.size = Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
                    child.fileCount = 1
                    count += 1
                    if count % 2000 == 0 { progress(count) }
                }
                node.children.append(child)
            }
            node.size = node.children.reduce(0) { $0 + $1.size }
            node.fileCount = node.children.reduce(0) { $0 + $1.fileCount }
            node.children.sort { $0.size > $1.size }
        }
        walk(root)
        progress(count)
        return root
    }
}

// MARK: - Treemap layout and cushion shading

struct RGB { var r: Double; var g: Double; var b: Double }
struct TreemapTile { let node: FileNode; let rect: CGRect }

enum Treemap {
    struct Output {
        let image: CGImage?
        let tiles: [TreemapTile]
        let boxes: [ObjectIdentifier: CGRect]
        let scale: CGFloat
    }

    /// Squarified layout: rows of children whose aspect ratios stay close to square.
    static func squarify(_ nodes: [FileNode], _ rect: CGRect, _ place: (FileNode, CGRect) -> Void) {
        var rest = ArraySlice(nodes.filter { $0.size > 0 })
        var total = rest.reduce(0.0) { $0 + Double($1.size) }
        var x = Double(rect.minX), y = Double(rect.minY)
        var w = Double(rect.width), h = Double(rect.height)

        while !rest.isEmpty && w > 0.01 && h > 0.01 && total > 0 {
            let scale = w * h / total, side = min(w, h)
            var row: [FileNode] = []
            var sum = 0.0, mx = 0.0, mn = Double.infinity, cur = Double.infinity
            while let first = rest.first {
                let a = Double(first.size) * scale
                let s2 = sum + a, bigM = max(mx, a), smallM = min(mn, a)
                let ratio = max(side * side * bigM / (s2 * s2), (s2 * s2) / (side * side * smallM))
                if !row.isEmpty && ratio > cur { break }
                row.append(first)
                rest = rest.dropFirst()
                sum = s2; mx = bigM; mn = smallM; cur = ratio
            }
            let thick = sum / side
            var off = 0.0
            for n in row {
                let len = Double(n.size) * scale / thick
                if w >= h { place(n, CGRect(x: x, y: y + off, width: thick, height: len)) }
                else { place(n, CGRect(x: x + off, y: y, width: len, height: thick)) }
                off += len
            }
            if w >= h { x += thick; w -= thick } else { y += thick; h -= thick }
            total -= row.reduce(0.0) { $0 + Double($1.size) }
        }
    }

    /// Mac-style rendering: rounded tiles with a soft top-lit gradient, folders drawn as
    /// labelled panels, and names on tiles that have room for them.
    static func render(root: FileNode, size: CGSize, scale: CGFloat, colors: [String: RGB]) -> Output {
        let pw = max(1, Int(size.width * scale)), ph = max(1, Int(size.height * scale))
        var tiles: [TreemapTile] = []
        var boxes: [ObjectIdentifier: CGRect] = [:]
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return Output(image: nil, tiles: [], boxes: [:], scale: scale)
        }
        // Work in points with y pointing down, like SwiftUI.
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: scale, y: -scale)

        var gradients: [String: CGGradient] = [:]
        func gradient(_ c: RGB, _ key: String) -> CGGradient? {
            if let g = gradients[key] { return g }
            let top: [CGFloat] = [(c.r + (255 - c.r) * 0.16) / 255, (c.g + (255 - c.g) * 0.16) / 255,
                                  (c.b + (255 - c.b) * 0.16) / 255, 1]
            let bottom: [CGFloat] = [c.r * 0.8 / 255, c.g * 0.8 / 255, c.b * 0.8 / 255, 1]
            let g = CGGradient(colorSpace: space, colorComponents: top + bottom, locations: [0, 1], count: 2)
            gradients[key] = g
            return g
        }
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            let rad = max(0, min(radius, r.width / 2 - 0.01, r.height / 2 - 0.01))
            return CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
        }

        let truncate = NSMutableParagraphStyle()
        truncate.lineBreakMode = .byTruncatingTail
        let folderAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor(white: 0.93, alpha: 0.62), .paragraphStyle: truncate]
        let fileAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(white: 1, alpha: 0.92), .paragraphStyle: truncate]
        let grey = RGB(r: 106, g: 106, b: 112)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        func rec(_ n: FileNode, _ r: CGRect, _ depth: Int) {
            boxes[ObjectIdentifier(n)] = r
            if n.isDir {
                guard r.width >= 2, r.height >= 2 else { return }
                var inner = r
                if depth > 0 {
                    ctx.setFillColor(CGColor(gray: 1, alpha: depth % 2 == 1 ? 0.05 : 0.035))
                    ctx.addPath(rounded(r.insetBy(dx: 1, dy: 1), min(7, r.width / 4, r.height / 4)))
                    ctx.fillPath()
                    if r.width > 70 && r.height > 44 {
                        (n.name as NSString).draw(in: CGRect(x: r.minX + 8, y: r.minY + 3,
                                                             width: r.width - 16, height: 15),
                                                  withAttributes: folderAttrs)
                        inner = CGRect(x: r.minX + 3, y: r.minY + 20, width: r.width - 6, height: r.height - 23)
                    } else {
                        inner = CGRect(x: r.minX + 3, y: r.minY + 3, width: r.width - 6, height: r.height - 6)
                    }
                }
                guard inner.width >= 1, inner.height >= 1 else { return }
                squarify(n.children, inner) { c, cr in rec(c, cr, depth + 1) }
                return
            }

            tiles.append(TreemapTile(node: n, rect: r))
            let t = r.insetBy(dx: 0.75, dy: 0.75)
            guard t.width > 0.4, t.height > 0.4 else { return }
            let c = colors[n.ext] ?? grey
            let path = rounded(t, min(4, t.width / 3, t.height / 3))
            if t.width * t.height < 20 {
                ctx.setFillColor(CGColor(red: c.r / 255, green: c.g / 255, blue: c.b / 255, alpha: 1))
                ctx.addPath(path)
                ctx.fillPath()
            } else if let g = gradient(c, n.ext) {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: t.minY), end: CGPoint(x: 0, y: t.maxY), options: [])
                ctx.restoreGState()
            }
            if t.width > 14 && t.height > 14 {
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
                ctx.setLineWidth(1)
                ctx.move(to: CGPoint(x: t.minX + 4, y: t.minY + 0.5))
                ctx.addLine(to: CGPoint(x: t.maxX - 4, y: t.minY + 0.5))
                ctx.strokePath()
            }
            if t.width > 90 && t.height > 34 {
                (n.name as NSString).draw(in: CGRect(x: t.minX + 7, y: t.maxY - 19, width: t.width - 14, height: 15),
                                          withAttributes: fileAttrs)
            }
        }

        rec(root, CGRect(origin: .zero, size: size), 0)
        NSGraphicsContext.restoreGraphicsState()
        return Output(image: ctx.makeImage(), tiles: tiles, boxes: boxes, scale: scale)
    }
}

// MARK: - View model

struct ExtStat: Identifiable {
    let ext: String
    var size: Int64
    var files: Int
    var id: String { ext }
}

struct TreeRowItem: Identifiable {
    let node: FileNode
    let depth: Int
    var id: UUID { node.id }
}

@MainActor
final class MapModel: ObservableObject {
    @Published var root: FileNode?
    @Published var zoom: FileNode?
    @Published var selected: FileNode?
    @Published var extSelected: String?
    @Published var scanning = false
    @Published var scanned = 0
    @Published var image: CGImage?
    @Published var imageScale: CGFloat = 2
    @Published var tiles: [TreemapTile] = []
    @Published var boxes: [ObjectIdentifier: CGRect] = [:]
    @Published var expanded: Set<UUID> = []
    @Published var exts: [ExtStat] = []

    var colors: [String: RGB] = [:]
    var canvasSize: CGSize = .zero
    private var scanTask: Task<Void, Never>?
    private var renderGen = 0

    static let palette: [RGB] = [
        // Crimson first, then macOS dark-mode system colors.
        RGB(r: 224, g: 36, b: 63), RGB(r: 255, g: 159, b: 10), RGB(r: 10, g: 132, b: 255),
        RGB(r: 48, g: 209, b: 88), RGB(r: 191, g: 90, b: 242), RGB(r: 100, g: 210, b: 255),
        RGB(r: 255, g: 214, b: 10), RGB(r: 94, g: 92, b: 230), RGB(r: 255, g: 55, b: 95),
        RGB(r: 102, g: 212, b: 207), RGB(r: 172, g: 142, b: 104), RGB(r: 152, g: 152, b: 157),
    ]

    var rows: [TreeRowItem] {
        guard let root else { return [] }
        var out: [TreeRowItem] = []
        func walk(_ n: FileNode, _ d: Int) {
            out.append(TreeRowItem(node: n, depth: d))
            if n.isDir && expanded.contains(n.id) { for c in n.children { walk(c, d + 1) } }
        }
        walk(root, 0)
        return out
    }

    var crumbs: [FileNode] {
        var out: [FileNode] = []
        var n = zoom
        while let x = n { out.insert(x, at: 0); n = x.parent }
        return out
    }

    func color(for ext: String) -> Color {
        let c = colors[ext] ?? RGB(r: 106, g: 106, b: 112)
        return Color(red: c.r / 255, green: c.g / 255, blue: c.b / 255)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Scan"
        if panel.runModal() == .OK, let url = panel.url { scan(url) }
    }

    func scan(_ url: URL) {
        scanTask?.cancel()
        scanning = true
        scanned = 0
        root = nil; zoom = nil; selected = nil; extSelected = nil; image = nil; tiles = []
        colors = [:]
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let tree = TreeScanner.scan(url) { n in Task { @MainActor in self?.scanned = n } }
            let stats = MapModel.extStats(tree)
            await MainActor.run {
                guard let self, !Task.isCancelled else { return }
                self.root = tree
                self.zoom = tree
                self.expanded = [tree.id]
                self.setExts(stats)
                self.scanning = false
                self.rerender()
            }
        }
    }

    func stopScan() {
        scanTask?.cancel()
        scanning = false
    }

    nonisolated static func extStats(_ root: FileNode) -> [ExtStat] {
        var m: [String: ExtStat] = [:]
        var stack = [root]
        while let n = stack.popLast() {
            if n.isDir {
                stack.append(contentsOf: n.children)
            } else {
                m[n.ext, default: ExtStat(ext: n.ext, size: 0, files: 0)].size += n.size
                m[n.ext]?.files += 1
            }
        }
        return m.values.sorted { $0.size > $1.size }
    }

    private func setExts(_ stats: [ExtStat]) {
        exts = stats
        for (i, e) in stats.enumerated() where colors[e.ext] == nil {
            colors[e.ext] = i < Self.palette.count ? Self.palette[i] : RGB(r: 106, g: 106, b: 112)
        }
    }

    func rerender() {
        guard let zoom, canvasSize.width > 1, canvasSize.height > 1 else { return }
        renderGen += 1
        let gen = renderGen, size = canvasSize, colors = colors
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        Task {
            try? await Task.sleep(nanoseconds: 50_000_000) // let window resizes settle
            guard gen == self.renderGen else { return }
            let out = await Task.detached(priority: .userInitiated) {
                Treemap.render(root: zoom, size: size, scale: scale, colors: colors)
            }.value
            guard gen == self.renderGen else { return }
            self.image = out.image
            self.imageScale = out.scale
            self.tiles = out.tiles
            self.boxes = out.boxes
        }
    }

    func node(at p: CGPoint) -> FileNode? { tiles.first { $0.rect.contains(p) }?.node }

    func selectAt(_ p: CGPoint) { if let n = node(at: p) { select(n, reveal: true) } }

    func select(_ n: FileNode, reveal: Bool) {
        selected = n
        if reveal {
            var p = n.parent
            while let x = p { expanded.insert(x.id); p = x.parent }
        }
    }

    func toggle(_ n: FileNode) {
        if expanded.contains(n.id) { expanded.remove(n.id) } else { expanded.insert(n.id) }
    }

    /// Double-click zooms one level deeper, into the folder under the pointer.
    func zoomInto(at p: CGPoint) {
        guard let hit = node(at: p), let z = zoom else { return }
        var c: FileNode? = hit
        while let x = c, x.parent !== z { c = x.parent }
        if let c, c.isDir { setZoom(c) }
    }

    func setZoom(_ n: FileNode) {
        zoom = n
        expanded.insert(n.id)
        rerender()
    }

    func zoomOut() { if let p = zoom?.parent { setZoom(p) } }

    func trashSelected() {
        guard let n = selected, let p = n.parent else { return }
        do { try FileManager.default.trashItem(at: n.url, resultingItemURL: nil) }
        catch { NSSound.beep(); return }
        p.children.removeAll { $0 === n }
        var a: FileNode? = p
        while let x = a {
            x.size -= n.size
            x.fileCount -= n.fileCount
            x.children.sort { $0.size > $1.size }
            a = x.parent
        }
        var z = zoom
        while let x = z { if x === n { zoom = p; break }; z = x.parent }
        selected = nil
        if let root { setExts(MapModel.extStats(root)) }
        objectWillChange.send()
        rerender()
    }
}

// MARK: - Views

struct MapView: View {
    @StateObject private var model = MapModel()
    @Local private var hover: FileNode? = nil
    @Local private var hoverPoint: CGPoint = .zero
    @Local private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Header(title: "Map", subtitle: "Every file, sized by the space it uses.")
                Spacer()
                if model.root != nil {
                    Button { model.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                        .disabled(model.zoom?.parent == nil)
                }
                Button("Choose Folder…") { model.chooseFolder() }
                Button("Scan Home") { model.scan(FileManager.default.homeDirectoryForCurrentUser) }
                    .buttonStyle(.borderedProminent)
            }

            if model.scanning {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanned \(model.scanned.formatted()) files…").monospacedDigit()
                    Button("Stop") { model.stopScan() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.root == nil {
                VStack(spacing: 10) {
                    Image(systemName: "square.grid.3x2.fill").font(.system(size: 40)).foregroundStyle(Color.crimson)
                    Text("Scan a folder to map it").font(.headline)
                    Text("Each block is a file. Bigger blocks use more space, colors show the file type, and the shading groups files by folder.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .padding(24)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                treeList
                extList.frame(width: 230)
            }
            .frame(height: 220)
            crumbBar
            treemap.frame(minHeight: 260)
            selectionBar
        }
        .confirmationDialog("Move “\(model.selected?.name ?? "")” to the Trash?", isPresented: $confirming) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
        } message: {
            Text("You can restore it from the Trash until you empty it.")
        }
    }

    private var treeList: some View {
        ScrollViewReader { proxy in
            List(model.rows) { row in
                TreeRowView(row: row, model: model)
                    .id(row.node.id)
                    .listRowBackground(model.selected === row.node ? Color.crimson.opacity(0.85) : Color.clear)
            }
            .onChange(of: model.selected?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .scrollContentBackground(.hidden)
        .moxaCard(padding: 4)
    }

    private var extList: some View {
        List(model.exts) { e in
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(model.color(for: e.ext)).frame(width: 10, height: 10)
                Text(e.ext == "(none)" ? "No extension" : ".\(e.ext)").lineLimit(1)
                Spacer()
                Text(formatBytes(e.size)).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.extSelected = model.extSelected == e.ext ? nil : e.ext }
            .listRowBackground(model.extSelected == e.ext ? Color.crimson.opacity(0.85) : Color.clear)
            .help("\(e.files.formatted()) files")
        }
        .scrollContentBackground(.hidden)
        .moxaCard(padding: 4)
    }

    private var crumbBar: some View {
        HStack(spacing: 4) {
            ForEach(model.crumbs) { n in
                Button(n.name) { model.setZoom(n) }
                    .buttonStyle(.plain)
                    .foregroundStyle(n === model.zoom ? .primary : .secondary)
                if n !== model.zoom {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            if let z = model.zoom {
                Text("\(formatBytes(z.size)) in \(z.fileCount.formatted()) files")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .font(.callout.weight(.medium))
    }

    private var treemap: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let img = model.image {
                    Image(decorative: img, scale: model.imageScale)
                        .resizable()
                        .interpolation(.none)
                } else {
                    Color.clear.overlay(ProgressView())
                }

                Canvas { ctx, size in
                    func tilePath(_ r: CGRect) -> Path {
                        let t = r.insetBy(dx: 0.75, dy: 0.75)
                        return Path(roundedRect: t, cornerRadius: max(0, min(4, t.width / 3, t.height / 3)))
                    }
                    if let ext = model.extSelected {
                        // Dim everything, then cut out the files of the chosen type.
                        ctx.drawLayer { layer in
                            layer.fill(Path(CGRect(origin: .zero, size: size)),
                                       with: .color(Color(white: 0.08).opacity(0.72)))
                            layer.blendMode = .destinationOut
                            for t in model.tiles where t.node.ext == ext {
                                layer.fill(tilePath(t.rect), with: .color(.black))
                            }
                        }
                    }
                    if let h = hover, h !== model.selected, let r = model.boxes[ObjectIdentifier(h)] {
                        ctx.fill(tilePath(r), with: .color(.white.opacity(0.18)))
                    }
                    if let s = model.selected, let r = model.boxes[ObjectIdentifier(s)] {
                        let ring = Path(roundedRect: r.insetBy(dx: 1.25, dy: 1.25),
                                        cornerRadius: max(0, min(6, r.width / 3, r.height / 3)))
                        ctx.drawLayer { glow in
                            glow.addFilter(.shadow(color: .crimson, radius: 6))
                            glow.stroke(ring, with: .color(Color(red: 0.94, green: 0.25, blue: 0.35)), lineWidth: 2.5)
                        }
                        ctx.stroke(Path(roundedRect: r.insetBy(dx: 3, dy: 3),
                                        cornerRadius: max(0, min(4, r.width / 3, r.height / 3))),
                                   with: .color(.white.opacity(0.85)), lineWidth: 1)
                    }
                }
                .allowsHitTesting(false)

                if let h = hover {
                    tooltip(h)
                        .offset(x: min(hoverPoint.x + 14, max(0, geo.size.width - 270)),
                                y: hoverPoint.y + 60 > geo.size.height ? hoverPoint.y - 50 : hoverPoint.y + 18)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(count: 2).onEnded { model.zoomInto(at: $0.location) }
                    .exclusively(before: SpatialTapGesture().onEnded { model.selectAt($0.location) })
            )
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hoverPoint = p
                    hover = model.node(at: p)
                case .ended:
                    hover = nil
                }
            }
            .onAppear { model.canvasSize = geo.size; model.rerender() }
            .onChange(of: geo.size) { _, s in model.canvasSize = s; model.rerender() }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: Custom.cornerRadius).fill(Color.moxaCard))
        .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(Color.moxaOutline))
    }

    private func tooltip(_ n: FileNode) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n.name).fontWeight(.semibold).lineLimit(1)
            Text("\(formatBytes(n.size)), \(tildePath(n.url.deletingLastPathComponent()))")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: 260, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(.ultraThickMaterial))
    }

    private var selectionBar: some View {
        HStack(spacing: 10) {
            if let s = model.selected {
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.name).fontWeight(.semibold).lineLimit(1)
                    Text(tildePath(s.url)).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Text(formatBytes(s.size)).monospacedDigit().foregroundStyle(.secondary)
                if let target = (s.isDir ? Optional(s) : s.parent), target !== model.zoom {
                    Button("Zoom In") { model.setZoom(target) }
                }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([s.url]) }
                Button("Move to Trash", role: .destructive) { confirming = true }
                    .disabled(s.parent == nil)
            } else {
                Text("Click a block to see what it is. Double-click to zoom in. Click a type to light up every file of that kind.")
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(minHeight: 30)
    }
}

struct TreeRowView: View {
    let row: TreeRowItem
    @ObservedObject var model: MapModel

    var body: some View {
        let n = row.node
        let share: Double = {
            guard let p = n.parent, p.size > 0 else { return 1 }
            return Double(n.size) / Double(p.size)
        }()
        HStack(spacing: 6) {
            Color.clear.frame(width: CGFloat(row.depth) * 14, height: 1)
            if n.isDir {
                Button { model.toggle(n) } label: {
                    Image(systemName: model.expanded.contains(n.id) ? "chevron.down" : "chevron.right")
                        .font(.caption2).frame(width: 12)
                }
                .buttonStyle(.plain)
                Image(systemName: "folder.fill").foregroundStyle(Color.crimson)
            } else {
                Color.clear.frame(width: 12, height: 1)
                RoundedRectangle(cornerRadius: 2).fill(model.color(for: n.ext)).frame(width: 10, height: 10)
            }
            Text(n.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            ProgressView(value: share).frame(width: 60)
            Text(String(format: "%.1f%%", share * 100))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
            Text(formatBytes(n.size)).monospacedDigit().frame(width: 70, alignment: .trailing)
            Text(n.isDir ? n.fileCount.formatted() : "")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
        }
        .font(.callout)
        .contentShape(Rectangle())
        .gesture(
            TapGesture(count: 2).onEnded { if n.isDir { model.setZoom(n) } }
                .exclusively(before: TapGesture().onEnded { model.select(n, reveal: false) })
        )
    }
}
