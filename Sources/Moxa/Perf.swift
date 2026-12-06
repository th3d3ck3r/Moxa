import Foundation
import AppKit

/// Notices when Moxa's main thread is stuck for a moment, and remembers what it was doing,
/// so a freeze can be traced to its cause instead of guessed at.
enum Perf {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var current = "drawing the window, or idle"
    nonisolated(unsafe) private static var lastBeat = CFAbsoluteTimeGetCurrent()
    nonisolated(unsafe) private static var entries: [String] = []
    nonisolated(unsafe) private static var beat: DispatchSourceTimer?
    nonisolated(unsafe) private static var watch: DispatchSourceTimer?
    nonisolated(unsafe) private static var stuckFor: Double = 0
    nonisolated(unsafe) private static var stuckIn = ""
    nonisolated(unsafe) private static var lastDrawn = "nothing yet"

    /// Called from a page as it draws, so a freeze during drawing can name the page.
    static func drew(_ page: String) {
        lock.lock(); lastDrawn = page; redraws[page, default: 0] += 1; lock.unlock()
    }
    nonisolated(unsafe) private static var redraws: [String: Int] = [:]
    nonisolated(unsafe) private static var launched = Date()

    /// Call at the start of a piece of main-thread work...
    static func mark(_ what: String) {
        lock.lock(); current = what; lock.unlock()
    }
    /// ...and when it finishes.
    static func done() {
        lock.lock(); current = "drawing the window, or idle"; lock.unlock()
    }

    static func start() {
        guard beat == nil else { return }
        launched = Date()
        // The main thread says "still here" 20 times a second...
        let b = DispatchSource.makeTimerSource(queue: .main)
        b.schedule(deadline: .now(), repeating: 0.05)
        b.setEventHandler {
            lock.lock(); lastBeat = CFAbsoluteTimeGetCurrent(); lock.unlock()
        }
        b.resume()
        beat = b
        // ...and a background thread notices when it goes quiet for more than 0.15 s.
        let w = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "moxa.perf", qos: .utility))
        w.schedule(deadline: .now() + 2, repeating: 0.05)
        w.setEventHandler {
            lock.lock()
            let gap = CFAbsoluteTimeGetCurrent() - lastBeat
            if gap > 0.15 {
                if gap > stuckFor {
                    stuckFor = gap
                    stuckIn = current.hasPrefix("drawing") ? current + " (last drawn: \(lastDrawn))" : current
                }
            } else if stuckFor > 0 {
                let f = DateFormatter()
                f.dateFormat = "HH:mm:ss"
                entries.append("\(f.string(from: Date()))  stuck \(String(format: "%.2f", stuckFor)) s  while: \(stuckIn)")
                if entries.count > 200 { entries.removeFirst(entries.count - 200) }
                stuckFor = 0
            }
            lock.unlock()
        }
        w.resume()
        watch = w
    }

    static var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    static var report: String {
        lock.lock(); defer { lock.unlock() }
        let head = "Moxa \(MoxaVersion.version) (\(MoxaVersion.build)) freeze report, \(entries.count) freezes since launch\n"
        let minutes = max(Date().timeIntervalSince(launched) / 60, 0.1)
        let counts = redraws.sorted { $0.value > $1.value }.prefix(8)
            .map { "\($0.key): \($0.value) (\(Int(Double($0.value) / minutes)) a minute)" }.joined(separator: "\n")
        return head + (entries.isEmpty ? "None recorded." : entries.joined(separator: "\n"))
            + "\n\nPage redraws since launch:\n" + counts
    }
}
