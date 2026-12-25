import AppKit
import SwiftUI
import Testing
@testable import CoreWarUI

private final class GridLayoutHost: NSHostingView<CoreGridView> {
    var passes = 0

    override func layout() {
        passes += 1
        super.layout()
    }
}

@MainActor
struct DisplayTests {
    @Test func pausedGridHasAFiniteAnimationSchedule() throws {
        let change = 1_234_567.25
        let frames = CoreGridView.fadeFrames(since: change)
        try #require(!frames.isEmpty && frames.count < 40)
        #expect(frames.first?.timeIntervalSinceReferenceDate == change)
        let end = try #require(frames.last).timeIntervalSinceReferenceDate
        #expect(end - change >= 1.2 && end - change <= 1.25)
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func pausedGridStopsRequestingLayoutAfterTheFade() async throws {
        let session = BattleSession()
        session.reset()
        let host = GridLayoutHost(rootView: CoreGridView(session: session, interactive: false))
        let bounds = NSRect(x: 0, y: 0, width: 640, height: 450)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        #expect(host.passes > 0)

        // An exhausted explicit TimelineView can still drive layout without
        // drawing another frame. Count actual layout passes, allowing a few
        // incidental AppKit updates while other tests run.
        try await Task.sleep(for: .milliseconds(1500))
        host.passes = 0
        try await Task.sleep(for: .milliseconds(400))
        #expect(host.passes < 8)
    }

    @Test func lessonChoicesFitTheMinimumWindow() throws {
        for dark in [false, true] {
            for pointer in [false, true] {
                let lesson = IntroLesson()
                if pointer {
                    lesson.predict(4292)
                    lesson.followPointer()
                    lesson.predict(3416)
                }
                let view = IntroLessonView(lesson: lesson).frame(width: 800, height: 540)
                let host = NSHostingView(rootView: view)
                let bounds = NSRect(x: 0, y: 0, width: 800, height: 540)
                let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.contentView = host
                defer { window.contentView = nil }
                host.frame = bounds
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                // SwiftUI draws these buttons itself. Measure the full
                // instructional column, including its bottom padding, to
                // catch choices or retry hints slipping below the fold.
                func scrollView(in view: NSView) -> NSScrollView? {
                    if let scroll = view as? NSScrollView { return scroll }
                    for child in view.subviews {
                        if let scroll = scrollView(in: child) { return scroll }
                    }
                    return nil
                }
                let column = try #require(scrollView(in: host))
                let size = try #require(column.documentView?.frame.size)
                #expect(size.height > 300)
                #expect(size.height <= column.contentSize.height + 1)
                #expect(size.width <= column.contentSize.width + 1)
            }
        }
    }

    @Test func processChartReplacesItsPlaceholderDuringPlayback() async throws {
        let session = BattleSession()
        session.slots[0].source = "SPL 0\nJMP 0"
        session.slots[1].source = "JMP 0"
        session.applyPreset(.nano)
        let frame = NSRect(x: 0, y: 0, width: 300, height: 78)
        let host = NSHostingView(rootView: ProcessSparkline(session: session)
            .frame(width: frame.width, height: frame.height))
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.frame = frame
        func hasWarriorInk() throws -> Bool {
            host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: frame))
            host.cacheDisplay(in: frame, to: image)
            // The empty message and board are neutral. A plotted line
            // contains many saturated pixels, even with dashed strokes.
            var hits = 0
            for x in stride(from: 10, to: image.pixelsWide - 10, by: 4) {
                for y in 0..<image.pixelsHigh {
                    guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if abs(color.redComponent - color.blueComponent) > 0.35 { hits += 1 }
                    if hits >= 10 { return true }
                }
            }
            return false
        }
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        #expect(try !hasWarriorInk())
        for _ in 0..<10 { session.stepCycle() }
        try #require(session.recorder.procSeries.count > 1)
        try await Task.sleep(for: .milliseconds(100))
        #expect(try hasWarriorInk())
    }

    /// Layout real native controls without opening windows or touching preferences.
    @Test func editorToolbarFits() throws {
        let session = BattleSession()
        session.loadBattle()
        for longName in [false, true] {
            if longName {
                session.loadSource(";redcode-88\n;name A very long warrior name to test truncation in a narrow window\nMOV 0, 1", intoSlot: 0)
            }
            for width: CGFloat in [360, 430, 560] {
                for appearance in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                   .accessibilityHighContrastDarkAqua] {
                    let view = EditorPane(session: session).frame(width: width, height: 300)
                    let host = NSHostingView(rootView: view)
                    host.appearance = NSAppearance(named: appearance)
                    host.frame = NSRect(x: 0, y: 0, width: width, height: 300)
                    host.layoutSubtreeIfNeeded()
                    var save: CGRect?
                    var picker: CGRect?
                    var menu: CGRect?
                    func inspect(_ view: NSView) {
                        let rect = view.convert(view.bounds, to: host)
                        if view is NSPopUpButton { menu = rect }
                        else if view is NSSegmentedControl { picker = rect }
                        else if view is NSButton { save = rect }
                        else if !(view is NSScrollView) { view.subviews.forEach { inspect($0) } }
                    }
                    inspect(host)
                    let controls = try #require(picker)
                    let button = try #require(save)
                    let selector = try #require(menu)
                    #expect(button.maxX + 6 <= controls.minX)
                    #expect(controls.maxX <= width - 4)
                    #expect(!selector.intersects(button))
                    #expect(!selector.intersects(controls))
                    #expect(selector.minX >= 0)
                }
            }
        }
    }

    @Test func markerLabelsStayInsideAndSeparate() {
        let size = CGSize(width: 430, height: 192)
        var boxes: [CGRect] = []
        for i in 0..<8 {
            let cell = CGRect(x: i * 4, y: 0, width: 4, height: 4)
            let label = CoreGridView.markerLabel(above: cell, width: 30, in: size, avoiding: boxes)
            #expect(CGRect(origin: .zero, size: size).contains(label))
            #expect(!boxes.contains(where: label.intersects))
            boxes.append(label)
        }
        #expect(Set((0..<8).map(Palette.processDash)).count == 8)
    }

    @Test func editorInksAndDiagnostics() throws {
        let editor = NSTextView()
        editor.string = "start ADD.AB #4, $3 ; 🐁\nEND\nﬆp"
        RedcodeHighlighter.highlight(editor, errorLines: [1])
        let storage = try #require(editor.textStorage)
        #expect(storage.attribute(.underlineStyle, at: 0, effectiveRange: nil) != nil)
        let string = editor.string as NSString
        let comment = try #require(storage.attribute(.foregroundColor, at: string.range(of: ";").location,
                                                    effectiveRange: nil) as? NSColor)
        #expect(comment == storage.attribute(.foregroundColor, at: string.range(of: "🐁").location + 1,
                                             effectiveRange: nil) as? NSColor)
        for name in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                     .accessibilityHighContrastDarkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            appearance.performAsCurrentDrawingAppearance {
                func luminance(_ color: NSColor) -> CGFloat {
                    guard let rgb = color.usingColorSpace(.sRGB) else {
                        Issue.record("The editor ink could not be resolved to sRGB.")
                        return .nan
                    }
                    func linear(_ n: CGFloat) -> CGFloat {
                        n <= 0.04045 ? n / 12.92 : pow((n + 0.055) / 1.055, 2.4)
                    }
                    return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                        + 0.0722 * linear(rgb.blueComponent)
                }
                let bg = luminance(.textBackgroundColor)
                for token in ["start", "ADD", ".AB", "#", "4", ";", "END"] {
                    guard let ink = storage.attribute(.foregroundColor, at: string.range(of: token).location,
                                                      effectiveRange: nil) as? NSColor else {
                        Issue.record("Missing editor ink")
                        continue
                    }
                    let fg = luminance(ink)
                    let ratio = (max(fg, bg) + 0.05) / (min(fg, bg) + 0.05)
                    #expect(ratio >= 4.5, "\(name) \(token) contrast \(ratio)")
                }
            }
        }
    }

    // Reproduce the complete split hierarchy, including the finished battle.
    @Test func rightPanelAfterSeekerBattle() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = BattleSession(containerDirectory: root)
        session.bootstrapWorkspace()
        session.seed = 3
        session.loadPair(try #require(Library.entry("seeker")), try #require(Library.entry("mice")))
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent))
        defer { defaults.removePersistentDomain(forName: root.lastPathComponent) }
        defaults.set(true, forKey: "hintSeen")
        let host = NSHostingView(rootView: ContentView(session: session).defaultAppStorage(defaults))
        let frame = NSRect(x: 0, y: 0, width: 1463, height: 907)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.frame = frame
        func settle() async throws {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
            host.layoutSubtreeIfNeeded()
        }
        try await settle()
        func all(_ v: NSView) -> [NSView] {
            [v] + (v is NSScrollView ? [] : v.subviews.flatMap(all))
        }
        let split = try #require(all(host).compactMap { $0 as? NSSplitView }.first(where: { $0.isVertical }))
        for _ in 0..<6993 { session.stepCycle() }
        session.roundEndAcknowledged = true
        try #require(session.totalSteps == 13985)
        for width: CGFloat in [360, 430, 560, 360] {
            split.setPosition(315, ofDividerAt: 0)
            split.setPosition(frame.width - width - split.dividerThickness, ofDividerAt: 1)
            for tab in [BattleSession.InspectorTab.cell, .watch, .warrior, .postMortem, .warrior] {
                session.inspectorTab = tab
                session.showAssembledView = tab == .watch || tab == .postMortem
                try await settle()
                let panel = try #require(split.arrangedSubviews.last)
                let children = all(panel)
                let pickers = children.compactMap { $0 as? NSSegmentedControl }
                let save = try #require(children.first { $0 is NSButton && !($0 is NSPopUpButton) })
                let editor = try #require(pickers.first { $0.segmentCount == 2 })
                let inspector = try #require(pickers.first { $0.segmentCount == 4 })
                func box(_ child: NSView) -> CGRect { child.convert(child.bounds, to: panel) }
                #expect(abs(panel.bounds.width - width) <= 1)
                #expect(box(save).maxX + 6 <= box(editor).minX)
                for picker in [editor, inspector] {
                    #expect(box(picker).minX >= 4)
                    #expect(box(picker).maxX <= panel.bounds.width - 4)
                    #expect(box(picker).width >= picker.intrinsicContentSize.width)
                }
                for child in children where child is NSSplitView || child is NSScrollView {
                    #expect(box(child).minX >= 0 && box(child).maxX <= panel.bounds.width)
                }
            }
        }
    }
}
