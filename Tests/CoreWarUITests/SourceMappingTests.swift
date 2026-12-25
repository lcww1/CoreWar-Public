import Testing
import Foundation
import AppKit
@testable import CoreWarUI
@testable import CoreWarKit

/// The source-line ↔ core-cell bridge: codeOrigin/sourceSite lookups, the
/// cell→editor reveal request, and the caret→grid glow address — including
/// the staleness gates that keep both honest against edited buffers.
@MainActor
@Suite struct SourceMappingTests {

    /// Four instructions on lines 3–6; ;name and ORG emit nothing.
    private let mappedSource = """
        ;name Mapped
                ORG s
        s       ADD.AB #4, $3
                MOV.I $2, @2
                JMP $-2
                DAT #0, #0
        """

    private func quickConfig() -> BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 8000, maxProcesses: 800,
                     maxLength: 100, minSeparation: 20)
    }

    /// Mapped pinned so its 4 cells WRAP the core boundary: 798, 799, 0, 1.
    private func wrappedSession() -> BattleSession {
        let session = BattleSession()
        session.config = quickConfig()
        session.slots[0].source = mappedSource
        session.slots[0].pinnedAddress = 798
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        return session
    }

    // MARK: - Lookups

    @Test func sourceRangesAndCaretAgreeWithAssemblerAcrossLineEndings() throws {
        let breaks = ["\r\n", "\r", "\n", "\u{000b}", "\u{000c}", "\u{0085}", "\u{2028}", "\u{2029}"]
        for separator in breaks {
            let source = [";name 💫", "", "JMP 0", "DAT 1, 2", ""].joined(separator: separator)
            let assembled = try Assembler.assembleOrThrow(source, config: .standard)
            #expect(assembled.sourceLines == [3, 4])
            let string = source as NSString
            let dat = string.range(of: "DAT 1, 2")
            #expect(RedcodeHighlighter.lineRange(4, in: string) == dat)
            #expect(RedcodeHighlighter.lineNumber(at: dat.location, in: string) == 4)
            #expect(RedcodeHighlighter.lineNumber(at: string.length, in: string) == 5)
            let editor = NSTextView(frame: .zero)
            editor.string = source
            RedcodeHighlighter.highlight(editor, errorLines: [4])
            let storage = try #require(editor.textStorage)
            #expect(storage.attribute(.underlineStyle, at: dat.location, effectiveRange: nil) != nil)
            #expect(storage.attribute(.underlineStyle, at: 0, effectiveRange: nil) == nil)
        }
    }

    @Test func validBuffersCanBePreviewedEvenIfTheRosterDidNotLoad() throws {
        let s = wrappedSession()
        s.slots[1].source = "NOT REDCODE"
        s.loadBattle()
        #expect(s.engine == nil)
        #expect(s.assembledPreview(for: 0)?.code.count == 4)
        #expect(s.assembledPreview(for: 1) == nil)
        s.slots[1].source = "MOV #WARRIORS, 1"
        #expect(s.assembledPreview(for: 1)?.code.first?.aValue == 2)
        #expect(!s.sourceMappingIsCurrent(1))
    }

    @Test func changesInUnicodeRepresentationInvalidateLoadedSource() {
        let session = wrappedSession()
        session.slots[0].source = ";name Caf\u{e9}\nJMP 0"
        session.loadBattle()
        session.slots[0].source = ";name Cafe\u{301}\nJMP 0"
        #expect(session.slots[0].isEdited)
        #expect(!session.sourceMappingIsCurrent(0))
    }

    @Test func codeOriginIsWrapSafe() {
        let session = wrappedSession()
        #expect(session.codeOrigin(of: 798)?.warrior == 0)
        #expect(session.codeOrigin(of: 798)?.offset == 0)
        #expect(session.codeOrigin(of: 1)?.warrior == 0)
        #expect(session.codeOrigin(of: 1)?.offset == 3)  // wrapped past 0
        #expect(session.codeOrigin(of: 400)?.warrior == 1)
        #expect(session.codeOrigin(of: 500) == nil)  // background
        // Delegation intact.
        #expect(session.originalCodeOwner(of: 1) == 0)
    }

    @Test func sourceSiteNamesTheProducingLine() {
        let session = wrappedSession()
        #expect(session.sourceSite(of: 798)?.line == 3)  // ADD
        #expect(session.sourceSite(of: 799)?.line == 4)  // MOV
        #expect(session.sourceSite(of: 0)?.line == 5)    // JMP
        #expect(session.sourceSite(of: 1)?.line == 6)    // DAT
        #expect(session.sourceSite(of: 500) == nil)
    }

    /// Hand-built warriors carry no table (empty = unavailable) — the
    /// lookup must bounds-check, not crash.
    @Test func missingLineTableYieldsNilNotCrash() {
        let session = wrappedSession()
        var stripped = session.slots[0].assembled!
        stripped.sourceLines = []
        session.slots[0].assembled = stripped
        #expect(session.codeOrigin(of: 798) != nil)
        #expect(session.sourceSite(of: 798) == nil)
    }

    // MARK: - Cell → editor reveal

    @Test func revealSelectsWarriorForcesSourceViewAndCountsUp() {
        let session = wrappedSession()
        session.selectedWarrior = 1
        session.showAssembledView = true
        session.revealSource(of: 799)
        #expect(session.selectedWarrior == 0)
        #expect(session.showAssembledView == false)
        #expect(session.editorReveal?.warrior == 0)
        #expect(session.editorReveal?.line == 4)
        let firstID = session.editorReveal?.id
        // Repeat reveal of the same cell must be observable: fresh id.
        session.revealSource(of: 799)
        #expect(session.editorReveal?.id != firstID)
    }

    @Test func revealRefusesStaleMappings() {
        let session = wrappedSession()
        session.slots[0].source += "\n; drifted"
        #expect(session.slots[0].isEdited == true)
        session.revealSource(of: 799)
        #expect(session.editorReveal == nil)
        // And after a failed load (engine nil'd), nothing fires either.
        let fresh = wrappedSession()
        fresh.slots[1].source = "NOT REDCODE"
        fresh.loadBattle()  // failLoad path
        fresh.revealSource(of: 799)
        #expect(fresh.editorReveal == nil)
    }

    // MARK: - Caret → grid glow

    @Test func cursorGlowTracksTheCaretIncludingWrap() {
        let session = wrappedSession()
        session.selectedWarrior = 0
        session.sourceCursorLine = 3
        #expect(session.cursorGlowAddress == 798)
        session.sourceCursorLine = 4
        #expect(session.cursorGlowAddress == 799)
        session.sourceCursorLine = 6
        #expect(session.cursorGlowAddress == 1)  // wrapped past the boundary
        session.sourceCursorLine = 1   // ;name — emits nothing
        #expect(session.cursorGlowAddress == nil)
        session.sourceCursorLine = 99  // beyond the buffer
        #expect(session.cursorGlowAddress == nil)
    }

    @Test func repeatedSourceLinePrefersInspectedCopyAndSkipsOverlaps() {
        let session = wrappedSession()
        session.slots[0].source = "FOR 3\nDAT 0, 0\nROF"
        session.slots[1].pinnedAddress = 798 // overlays the first generated cell
        session.loadBattle()
        session.sourceCursorLine = 2
        #expect(session.cursorGlowAddress == 799)
        session.sourceCursorLine = 1
        session.inspectCell(0)
        session.revealSource(of: 0)
        #expect(session.sourceCursorLine == 2)
        #expect(session.cursorGlowAddress == 0)
    }

    @Test func cursorGlowRespectsEveryGate() {
        let session = wrappedSession()
        session.selectedWarrior = 0
        session.sourceCursorLine = 3
        #expect(session.cursorGlowAddress == 798)
        session.showAssembledView = true
        #expect(session.cursorGlowAddress == nil)
        session.showAssembledView = false
        session.battleFocusMode = true
        #expect(session.cursorGlowAddress == nil)
        session.battleFocusMode = false
        session.slots[0].source += "\n; drifted"
        #expect(session.cursorGlowAddress == nil)  // stale mapping
    }

    // MARK: - Match-replay truthfulness

    @Test func replayStampsFrozenSourceSoEditsReadAsEdits() async throws {
        let session = BattleSession()
        session.config = quickConfig()
        session.slots[0].source = mappedSource
        session.slots[1].source = Scenarios.impSource
        session.matchRounds = 2
        session.loadBattle()
        let match = try await finishedMatch(session)
        // Drift slot 0's buffer AFTER the match froze its code.
        session.slots[0].source += "\n; post-match tinkering"
        session.replayRound(match.results[0])
        #expect(session.phase == .loaded)
        #expect(session.slots[0].isEdited == true)   // buffer ≠ frozen source
        #expect(session.sourceMappingIsCurrent(0) == false)
        #expect(session.slots[1].isEdited == false)  // untouched slot stays true
        #expect(session.sourceMappingIsCurrent(1) == true)
    }
}
