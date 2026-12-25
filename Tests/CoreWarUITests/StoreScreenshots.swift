import AppKit
import ImageIO
import UniformTypeIdentifiers
import SwiftUI
import Testing
@testable import CoreWarUI
import CoreWarKit

/// Capture real app views from deterministic battles. This is opt-in so the
/// normal suite never writes marketing assets or depends on a display scale.
@MainActor
struct StoreScreenshots {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["COREWAR_STORE_DIR"] != nil))
    func capture() async throws {
        let directory = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["COREWAR_STORE_DIR"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = BattleSession(containerDirectory: root)
        session.bootstrapWorkspace()
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: root.lastPathComponent) }
        defaults.set(true, forKey: "dismissedMigrationOffer")
        defaults.set(true, forKey: "hintSeen")

        func render<V: View>(_ name: String, _ content: V, dark: Bool, width: Int = 1440) async throws {
            let height = width * 5 / 8
            let frame = NSRect(x: 0, y: 0, width: width, height: height)
            let view = content.defaultAppStorage(defaults)
                .frame(width: frame.width, height: frame.height)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(1150))
            host.layoutSubtreeIfNeeded()
            try Self.writePNG(host, to: directory.appendingPathComponent(name + ".png"))
            window.contentView = nil
        }

        let intro = IntroLesson()
        try await render("06-your-turn", IntroLessonView(lesson: intro), dark: true, width: 1280)
        session.applyScenario(Library.scenarios[1])
        session.addWarrior(source: Scenarios.impSource)
        session.loadBattle()
        session.selectedWarrior = 1
        for _ in 0..<3430 { session.stepCycle() }
        session.showAssembledView = false
        session.inspectorTab = .warrior
        try await render("01-battle", ContentView(session: session), dark: true)
        let lesson = IntroLesson()
        lesson.predict(4292)
        lesson.followPointer()
        lesson.predict(3424)
        await lesson.runOriginal()
        try #require(lesson.page == .loss && lesson.failure == nil)
        try await render("02-lesson", IntroLessonView(lesson: lesson), dark: false, width: 1280)
        session.applyScenario(Library.scenarios[0])
        session.showAssembledView = false
        session.inspectorTab = .cell
        session.applyPreset(.nano)
        session.loadBattle()
        for _ in 0..<13 { session.stepCycle() }
        session.revealCell(31)
        try await render("03-nano", ContentView(session: session), dark: true)
        session.applyPreset(.tiny)
        session.loadPair(try #require(Library.entry("mice")), try #require(Library.entry("dwarf")))
        session.ringViewPreferred = true
        for _ in 0..<670 { session.stepCycle() }
        session.showAssembledView = true
        session.inspectorTab = .warrior
        try await render("04-ring", ContentView(session: session), dark: false)
        // Run the comparison with its own lesson and recording.
        let comparison = IntroLesson()
        comparison.predict(4292)
        comparison.followPointer()
        comparison.predict(3424)
        await comparison.runOriginal()
        comparison.edit()
        comparison.digit = "5"
        await comparison.runVariation()
        try #require(comparison.page == .compare && comparison.failure == nil)
        try await render("05-comparison", IntroLessonView(lesson: comparison), dark: true, width: 1280)
    }

    static func writePNG(_ host: NSView, to output: URL) throws {
        let frame = host.bounds
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: frame))
        host.cacheDisplay(in: frame, to: image)
        // Deliver native-size, opaque sRGB PNGs, including on non-Retina displays.
        let pixels = try #require(image.cgImage)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let surface = try #require(CGContext(data: nil, width: pixels.width, height: pixels.height,
            bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        surface.draw(pixels, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        let file = try #require(CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(file, try #require(surface.makeImage()), nil)
        try #require(CGImageDestinationFinalize(file))
        let size = try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        try #require(size > 35_000)
    }
}
