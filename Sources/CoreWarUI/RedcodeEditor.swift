/// Syntax-highlighting Redcode editor per ui-spec §7 (⚠︎OPEN U2 resolved:
/// bare NSTextView). Lightweight line-based lexer — independent of the
/// assembler — colors opcodes, modifiers, mode sigils, numbers, labels, and
/// comments; error lines get a red-tinted background.

import SwiftUI
import AppKit
import CoreWarKit

struct RedcodeEditor: NSViewRepresentable {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var text: String
    let bufferID: UUID
    var errorLines: Set<Int>
    /// Scroll-and-flash request (cell → source reveal); the monotonic id
    /// makes repeat reveals of the same line observable.
    var reveal: BattleSession.EditorRevealRequest? = nil
    var onEdit: () -> Void
    /// Reports the caret's 1-based line (drives the grid's cursor glow).
    var onCursorLine: (Int) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        // UndoManager() is MainActor-isolated; create it here (MainActor)
        // and hand it to the nonisolated coordinator.
        Coordinator(self, undoManager: UndoManager())
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let textView = scroll.documentView as! NSTextView
        textView.setAccessibilityLabel("Redcode source")
        textView.delegate = context.coordinator
        textView.font = RedcodeHighlighter.font
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 6, height: 8)
        context.coordinator.withProgrammaticSelection { textView.string = text }
        RedcodeHighlighter.highlight(textView, errorLines: errorLines)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        let switched = context.coordinator.parent.bufferID != bufferID
        let replaceText = switched || !textView.string.utf8.elementsEqual(text.utf8)
        let diagnosticsChanged = context.coordinator.parent.errorLines != errorLines
        context.coordinator.parent = self
        if replaceText {
            // External buffer replacement (warrior switch, Library load):
            // purge undo so ⌘Z can't splice another warrior's text in here.
            context.coordinator.undoManager.removeAllActions()
            let selection = textView.selectedRange()
            let clamped = NSRange(
                location: min(selection.location, (text as NSString).length), length: 0)
            context.coordinator.withProgrammaticSelection {
                textView.string = text
                textView.setSelectedRange(clamped)
            }
        }
        if replaceText || diagnosticsChanged {
            RedcodeHighlighter.highlight(textView, errorLines: errorLines)
        }
        // Reveal handling AFTER the text sync: a same-transaction warrior
        // switch must target the NEW buffer. The id guard makes this
        // idempotent across make/update passes and later nil deliveries.
        if let reveal, reveal.id != context.coordinator.lastHandledRevealID {
            context.coordinator.lastHandledRevealID = reveal.id
            if let range = RedcodeHighlighter.lineRange(
                reveal.line, in: textView.string as NSString) {
                textView.scrollRangeToVisible(range)
                context.coordinator.withProgrammaticSelection {
                    textView.setSelectedRange(NSRange(location: range.location, length: 0))
                }
                if !reduceMotion { textView.showFindIndicator(for: range) }
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RedcodeEditor
        /// Editor-owned undo stack, purged on external buffer replacement.
        let undoManager: UndoManager
        /// Last reveal id handled — makes reveal handling idempotent.
        var lastHandledRevealID = 0
        /// Suppresses the selection delegate for programmatic caret moves:
        /// AppKit delivers it synchronously, and an @Observable write from
        /// inside updateNSView is a state-modification-during-update hazard.
        private var isProgrammaticSelection = false

        init(_ parent: RedcodeEditor, undoManager: UndoManager) {
            self.parent = parent
            self.undoManager = undoManager
        }

        func withProgrammaticSelection(_ body: () -> Void) {
            isProgrammaticSelection = true
            body()
            isProgrammaticSelection = false
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undoManager
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            parent.onEdit()
            RedcodeHighlighter.highlight(textView, errorLines: parent.errorLines)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isProgrammaticSelection,
                  let textView = notification.object as? NSTextView else { return }
            parent.onCursorLine(RedcodeHighlighter.lineNumber(
                at: textView.selectedRange().location, in: textView.string as NSString))
        }
    }
}

@MainActor
enum RedcodeHighlighter {
    static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    // System accent colours are intended for icons and fills. Small source
    // text needs darker inks on white and lighter inks on the dark editor.
    // Dynamic colours follow a live appearance change without touching undo.
    private static func ink(light: Int, dark: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua
            ])
            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let high = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
            let rgb = isDark ? dark : light
            func channel(_ shift: Int) -> CGFloat {
                let value = CGFloat((rgb >> shift) & 255) / 255
                return high ? (isDark ? 0.4 : 0) + 0.6 * value : value
            }
            return NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
        }
    }

    private static let opcodeColor = ink(light: 0x004EA3, dark: 0x72B9FF)
    private static let modifierColor = ink(light: 0x006268, dark: 0x5ADCDF)
    private static let modeColor = ink(light: 0x914200, dark: 0xFFAB55)
    private static let numberColor = ink(light: 0x71289B, dark: 0xDB9CFF)
    private static let labelColor = ink(light: 0x12622D, dark: 0x65DB85)
    private static let commentColor = ink(light: 0x55555B, dark: 0xB8B8C0)
    private static let pseudoColor = ink(light: 0xA01242, dark: 0xFF85A2)

    private static let opcodes: Set<String> = [
        "DAT", "MOV", "ADD", "SUB", "MUL", "DIV", "MOD", "JMP", "JMZ", "JMN",
        "DJN", "SPL", "SEQ", "SNE", "SLT", "CMP", "NOP", "LDP", "STP",
        "DJZ", "JMG",  // Dewdney 1984 historicals
    ]
    private static let pseudoOps: Set<String> = ["ORG", "END", "EQU", "FOR", "ROF"]
    private static let modeSigils = Set("#$*@{<}>")

    /// Match the assembler's Character.isNewline, including CRLF as one
    /// break and VT/FF as breaks. NSTextView uses UTF-16 offsets.
    private static func enumerateLines(
        in source: NSString, visit: (Int, NSRange) -> Bool
    ) {
        var line = 1
        var start = 0
        var offset = 0
        for character in source as String {
            let next = offset + character.utf16.count
            if character.isNewline {
                guard visit(line, NSRange(location: start, length: offset - start)) else { return }
                line += 1
                start = next
            }
            offset = next
        }
        _ = visit(line, NSRange(location: start, length: offset - start))
    }

    static func lineNumber(at location: Int, in source: NSString) -> Int {
        var result = 1
        enumerateLines(in: source) { line, range in
            guard range.location <= location else { return false }
            result = line
            return NSMaxRange(range) < location
        }
        return result
    }

    static func lineRange(_ line: Int, in source: NSString) -> NSRange? {
        var found: NSRange?
        enumerateLines(in: source) { current, lineRange in
            if current == line { found = lineRange }
            return current < line
        }
        return found
    }

    static func highlight(_ textView: NSTextView, errorLines: Set<Int>) {
        guard let storage = textView.textStorage else { return }
        let source = textView.string as NSString
        let fullRange = NSRange(location: 0, length: source.length)
        storage.beginEditing()
        storage.setAttributes(
            [.font: font, .foregroundColor: NSColor.textColor], range: fullRange)

        enumerateLines(in: source) { lineNumber, lineRange in
            guard lineRange.length > 0 else { return true }
            highlightLine(source, lineRange: lineRange, in: storage)
            if errorLines.contains(lineNumber) {
                storage.addAttributes([
                    .backgroundColor: NSColor.systemRed.withAlphaComponent(0.09),
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ], range: lineRange)
            }
            return true
        }
        storage.endEditing()
    }

    private static func highlightLine(
        _ source: NSString, lineRange: NSRange, in storage: NSTextStorage
    ) {
        let line = source.substring(with: lineRange)
        let characters = Array(line)

        // NSTextStorage indexes UTF-16, including both halves of an emoji.
        var offsets = [0]
        offsets.reserveCapacity(characters.count + 1)
        for character in characters {
            offsets.append(offsets[offsets.count - 1] + character.utf16.count)
        }

        func color(_ start: Int, _ length: Int, _ color: NSColor) {
            storage.addAttribute(
                .foregroundColor, value: color,
                range: NSRange(location: lineRange.location + offsets[start], length: offsets[start + length] - offsets[start]))
        }

        // Comment: everything from ';'.
        var codeEnd = characters.count
        if let semicolon = characters.firstIndex(of: ";") {
            color(semicolon, characters.count - semicolon, commentColor)
            codeEnd = semicolon
        }

        var index = 0
        var sawOpcode = false
        while index < codeEnd {
            let c = characters[index]
            if c.isWhitespace || c == "," || c == "(" || c == ")" || c == "+" || c == "-" {
                index += 1
                continue
            }
            if modeSigils.contains(c), sawOpcode {
                color(index, 1, modeColor)
                index += 1
                continue
            }
            if c.isNumber {
                var end = index
                while end < codeEnd, characters[end].isNumber { end += 1 }
                color(index, end - index, numberColor)
                index = end
                continue
            }
            if c.isLetter || c == "_" {
                var end = index
                while end < codeEnd,
                      characters[end].isLetter || characters[end].isNumber
                        || characters[end] == "_" || characters[end] == "." {
                    end += 1
                }
                let token = characters[index..<end].prefix { $0 != "." }
                let base = String(token).uppercased()
                if opcodes.contains(base) {
                    // Uppercasing a ligature can change its length.
                    let baseLength = token.count
                    color(index, baseLength, opcodeColor)
                    if end - index > baseLength {
                        color(index + baseLength, end - index - baseLength, modifierColor)
                    }
                    sawOpcode = true
                } else if pseudoOps.contains(base) {
                    color(index, end - index, pseudoColor)
                    sawOpcode = true
                } else {
                    color(index, end - index, sawOpcode ? NSColor.textColor : labelColor)
                }
                index = end
                continue
            }
            index += 1
        }
    }
}
