import AppKit
import SwiftUI
import Testing
@testable import CoreWarUI

/// Optional captures of real, seeded battles. Uses the application view,
/// playback clock and templates, with no access to the student's workspace.
@MainActor
struct BattleCaptures {
    enum Battle: CaseIterable {
        case copies, mix, tournament

        var seed: UInt64 {
            switch self {
            case .copies: 42
            case .mix: 2
            case .tournament: 19
            }
        }

        var sources: [String] {
            func copies(_ hops: [Int]) -> [String] { hops.map { Library.replicatorTemplate(hop: $0) } }
            func bombers(_ steps: [Int]) -> [String] { steps.map { Library.bomberTemplate(step: $0, splBombs: false) } }
            switch self {
            case .copies: return copies([91, 92, 89, 88, 176, 183])
            case .mix: return bombers([91, 89]) + copies([176, 183]) + bombers([181, 179])
            case .tournament:
                return ["mice", "dwarf", "gemini", "fang", "impring", "seeker", "imp"].map { Library.entry($0)!.source }
            }
        }

        var still: (name: String, step: Int) {
            switch self {
            case .copies: ("07-replicators", 72_000)
            case .mix: ("08-diagonals", 53_399)
            case .tournament: ("09-seven-warriors", 31_378)
            }
        }

        var frames: Range<Int> {
            switch self {
            case .copies: 0..<180
            case .mix: 180..<300
            case .tournament: 300..<600
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["COREWAR_STORE_DIR"] != nil ||
        ProcessInfo.processInfo.environment["COREWAR_MOVIE_DIR"] != nil))
    func record() async throws {
        for variable in ["COREWAR_STORE_DIR", "COREWAR_MOVIE_DIR"] {
            guard let path = ProcessInfo.processInfo.environment[variable] else { continue }
            let output = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            for battle in Battle.allCases {
                try await capture(battle, output: output, movie: variable == "COREWAR_MOVIE_DIR")
            }
        }
    }

    private func capture(_ battle: Battle, output: URL, movie: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent))
        defer {
            defaults.removePersistentDomain(forName: root.lastPathComponent)
            try? FileManager.default.removeItem(at: root)
        }
        defaults.set(true, forKey: "dismissedMigrationOffer")
        defaults.set(true, forKey: "hintSeen")
        let session = BattleSession(containerDirectory: root)
        session.bootstrapWorkspace()
        for (i, source) in battle.sources.enumerated() {
            if i < 2 { session.loadSource(source, intoSlot: i) }
            else { session.addWarrior(source: source) }
            if session.slots[i].hasUnsavedChanges { _ = try session.saveToLibrary(slot: i) }
        }
        session.seed = battle.seed
        session.loadBattle()
        try #require(session.loadError == nil)
        session.selectedWarrior = battle == .tournament ? 1 : 0
        session.inspectorTab = .warrior
        session.pauseOnElimination = false
        session.detectStasis = false
        session.speedIndex = battle == .tournament ? 6 : 7
        session.play()
        // Drive the same ticks as normal playback, independent of capture cost.
        session.cancelRun()
        defer { session.pause() }
        let frame = NSRect(x: 0, y: 0, width: 1440, height: movie ? 810 : 900)
        let view = ContentView(session: session).defaultAppStorage(defaults)
            .frame(width: frame.width, height: frame.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .accessibilityHighContrastDarkAqua)
        window.contentView = host
        defer { window.contentView = nil }
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        let start = movie ? (battle == .copies ? 6_000 : 0) : battle.still.step
        while session.isRunning && session.position < start { session.tickFrame() }

        if !movie {
            try #require(session.position == battle.still.step)
            session.roundEndAcknowledged = true
            session.inspectorTab = .warrior
            try await Task.sleep(for: .milliseconds(350))
            host.layoutSubtreeIfNeeded()
            try StoreScreenshots.writePNG(host, to: output.appendingPathComponent(battle.still.name + ".png"))
            return
        }

        // Two 60 Hz simulation ticks per 30 fps video frame. Let the final
        // round summary stay on screen for the last two seconds.
        for index in battle.frames {
            for _ in 0..<2 where session.isRunning { session.tickFrame() }
            if battle == .mix { session.roundEndAcknowledged = true }
            try await Task.sleep(for: .milliseconds(24))
            host.layoutSubtreeIfNeeded()
            let url = output.appendingPathComponent(String(format: "%04d.png", index))
            try autoreleasepool { try StoreScreenshots.writePNG(host, to: url) }
        }
        if battle != .copies {
            try #require(session.phase == .ended && session.position == battle.still.step)
        }
    }
}
