import AppKit
import SwiftUI
import Testing
@testable import CoreWarUI

@MainActor
struct DisplayTests {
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
