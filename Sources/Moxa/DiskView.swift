import SwiftUI
import AppKit

struct DiskEntry: Identifiable {
    let id: URL
    var size: Int64?
    let canOpen: Bool
}

@MainActor
final class DiskModel: ObservableObject {
    @Published var path: [URL] = [FileManager.default.homeDirectoryForCurrentUser]
    @Published var entries: [DiskEntry] = []
    @Published var loading = false
    private var task: Task<Void, Never>?

    var current: URL { path.last! }
    var sorted: [DiskEntry] { entries.sorted { ($0.size ?? -1) > ($1.size ?? -1) } }
    var total: Int64 { entries.compactMap(\.size).reduce(0, +) }

    func load() {
        task?.cancel()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: current, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey])) ?? []
        entries = urls.map { url in
            let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return DiskEntry(id: url, size: nil,
                             canOpen: v?.isDirectory == true && v?.isPackage != true)
        }
        loading = true
        task = Task.detached(priority: .userInitiated) { [urls] in
            for url in urls {
                if Task.isCancelled { return }
                let size = FileSizer.size(of: url)
                await MainActor.run {
                    if let i = self.entries.firstIndex(where: { $0.id == url }) { self.entries[i].size = size }
                }
            }
            await MainActor.run { self.loading = false }
        }
    }

    func open(_ url: URL) { path.append(url); load() }
    func up() { if path.count > 1 { path.removeLast(); load() } }

    func trash(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        load()
    }
}

struct DiskView: View {
    @StateObject private var model = DiskModel()
    private let palette: [Color] = [.crimson, Color(red: 0.71, green: 0.11, blue: 0.21), Color(red: 0.62, green: 0.08, blue: 0.16), .crimsonDeep, Color(white: 0.42)]

    private var segments: [(String, Int64, Color)] {
        let measured = model.sorted.filter { ($0.size ?? 0) > 0 }
        var segs = measured.prefix(5).enumerated().map { i, e in
            (e.id.lastPathComponent, e.size ?? 0, palette[i])
        }
        let rest = measured.dropFirst(5).compactMap(\.size).reduce(0, +)
        if rest > 0 { segs.append(("Everything else", rest, Color.secondary.opacity(0.35))) }
        return segs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Header(title: "Disk", subtitle: "See which folders take up space. Sizes fill in as they’re measured.")

            HStack(spacing: 10) {
                Button { model.up() } label: { Image(systemName: "chevron.left") }
                    .disabled(model.path.count < 2)
                Text(tildePath(model.current)).font(.headline).lineLimit(1).truncationMode(.head)
                Spacer()
                if model.loading { ProgressView().controlSize(.small) }
                Text(formatBytes(model.total)).monospacedDigit().foregroundStyle(.secondary)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.current]) }
            }
            .moxaCard(padding: 10)

            StrataBar(segments: segments)
                .moxaCard()

            List(model.sorted) { entry in
                row(entry)
            }
            .scrollContentBackground(.hidden)
            .moxaCard(padding: 4)
            .animation(Motion.smooth, value: model.sorted.map(\.id))
        }
        .padding(24)
        .onAppear { if model.entries.isEmpty { model.load() } }
    }

    private func row(_ entry: DiskEntry) -> some View {
        let fraction = model.total > 0 ? Double(entry.size ?? 0) / Double(model.total) : 0
        return HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.id.path))
                .resizable().frame(width: 18, height: 18)
            Text(entry.id.lastPathComponent).lineLimit(1)
            Spacer()
            ProgressView(value: fraction).frame(width: 120)
            Text(entry.size.map(formatBytes) ?? "…")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
            if entry.canOpen {
                Button { model.open(entry.id) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless)
            } else {
                Color.clear.frame(width: 14)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if entry.canOpen { model.open(entry.id) } }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.id]) }
            Button("Move to Trash", role: .destructive) { model.trash(entry.id) }
        }
    }
}

struct StrataBar: View {
    let segments: [(String, Int64, Color)]

    var body: some View {
        let total = max(segments.map(\.1).reduce(0, +), 1)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(seg.2)
                            .frame(width: max(2, (geo.size.width - CGFloat(segments.count * 2))
                                              * CGFloat(seg.1) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 22)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], spacing: 4) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    HStack(spacing: 6) {
                        Circle().fill(seg.2).frame(width: 8, height: 8)
                        Text(seg.0).lineLimit(1)
                        Text(formatBytes(seg.1)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.caption)
                }
            }
        }
    }
}
