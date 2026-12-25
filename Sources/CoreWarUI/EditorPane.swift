/// Editor pane per ui-spec §7, M3 edition: syntax-highlighted NSTextView with
/// error-line tinting, assemble-on-idle diagnostics, and the Source/Assembled
/// toggle — the assembled view is the canonical load-file text, where default
/// modifiers stop being magic.

import SwiftUI
import CoreWarKit

public struct EditorPane: View {
    @Bindable private var session: BattleSession
    @State private var saveError: String? = nil
    /// Filename of the last save; while set, the save button shows a green
    /// checkmark (layout-neutral — a transient caption jolted narrow panes).
    @State private var savedFilename: String? = nil
    @State private var savedCaptionClear: Task<Void, Never>? = nil

    public init(session: BattleSession) {
        self.session = session
    }

    private var showAssembled: Bool { session.showAssembledView }

    /// The editor follows the app-wide selection (ui-spec v0.3).
    private var tab: Int { session.selectedWarrior }

    public var body: some View {
        VStack(spacing: 0) {
            // Measure the native segmented control at its intrinsic width.
            // An undersized frame makes AppKit draw over the Save button.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    warriorSelector
                    Spacer(minLength: 0)
                    saveButton
                    viewPicker
                }
                VStack(alignment: .leading, spacing: 6) {
                    warriorSelector
                    HStack(spacing: 12) {
                        saveButton
                        viewPicker
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .alert(
                "Couldn't Save Warrior",
                isPresented: Binding(
                    get: { saveError != nil },
                    set: { if !$0 { saveError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }

            Divider()

            if showAssembled {
                ScrollView {
                    Text(assembledText)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .textSelection(.enabled)
                }
            } else if let slot = currentSlot {
                RedcodeEditor(
                    text: sourceBinding(for: slot.bufferID),
                    bufferID: slot.bufferID,
                    errorLines: Set(currentDiagnostics.map(\.line)),
                    reveal: session.editorReveal?.warrior == tab ? session.editorReveal : nil,
                    onEdit: { session.scheduleValidate() },
                    onCursorLine: { session.sourceCursorLine = $0 })
                    .onDisappear { session.sourceCursorLine = nil }
            }

            if !showAssembled, !currentDiagnostics.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        // Rows capture their diagnostic by value — never
                        // subscript the live array, which is replaced under
                        // the view by assemble-on-idle (crash regression).
                        ForEach(Array(currentDiagnostics.enumerated()), id: \.offset) { _, diagnostic in
                            Text("\(diagnostic.severity == .error ? "Error" : "Warning") on line \(diagnostic.line) · \(diagnostic.message)")
                                .font(.caption.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 100)
            }

            if session.slots.indices.contains(tab), session.slots[tab].isEdited {
                Divider()
                Text("Edited — Reset (⌘R) to assemble and reload")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }

            if currentSlot?.hasUnsavedChanges == true {
                Text("Unsaved warrior · ⌘S to save to My Warriors")
                    .font(.caption).padding(4)
            }

            // Menu-path (⌘S) save failures land here — the File menu has no
            // alert of its own. Cleared by the next successful save.
            if let libraryError = session.userLibrary.lastError {
                Divider()
                Text("Library: \(libraryError)")
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
        }
        // Consume the reveal once the editor has had its update pass
        // (guideRequested pattern). The async hop avoids mutating state
        // inside the update that delivered the request; the coordinator's
        // id guard makes the trailing nil delivery a no-op.
        .onChange(of: session.editorReveal) { _, request in
            guard request != nil else { return }
            Task { @MainActor in session.editorReveal = nil }
        }
        // Belt-and-braces: the computed glow already gates on the assembled
        // view, but a stale caret line has no business outliving the editor.
        .onChange(of: currentSlot?.bufferID) { _, _ in
            savedCaptionClear?.cancel()
            savedFilename = nil
            session.sourceCursorLine = nil
        }
        .onChange(of: session.showAssembledView) { _, assembled in
            if assembled { session.sourceCursorLine = nil }
        }
    }

    private var warriorSelector: some View {
        let name = currentSlot?.displayName ?? "—"
        let unsaved = currentSlot?.hasUnsavedChanges == true
        return HStack(spacing: 5) {
            Menu("W\(tab + 1)  \(name)") {
                ForEach(Array(session.slots.enumerated()), id: \.offset) { index, slot in
                    Button {
                        session.selectedWarrior = index
                    } label: {
                        Text("\(index == tab ? "✓" : "  ") W\(index + 1)  \(slot.displayName)\(slot.hasUnsavedChanges ? " •" : "")")
                    }
                }
            }
            .lineLimit(1)
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 210)
            .accessibilityLabel("W\(tab + 1) \(name)\(unsaved ? ", unsaved" : "")")
            .help("W\(tab + 1) \(name) (⌘1–⌘\(session.slots.count) to switch)")
            if unsaved {
                Text("•").fixedSize().accessibilityHidden(true)
            }
            if let dialect = currentSlot?.declaredDialect, let label = dialect.badgeLabel {
                Text(label)
                    .font(.caption2)
                    .fixedSize()
                    .help(dialect.badgeHelp ?? "")
            }
        }
    }

    private var saveButton: some View {
        Button {
            saveCurrentWarrior()
        } label: {
            // Saved confirmation swaps the glyph in place — inserting
            // a "Saved ✓" text here re-laid-out the whole header and
            // visibly jolted it in narrow panes.
            Image(systemName: savedFilename != nil
                ? "checkmark.circle.fill" : "square.and.arrow.down")
                .foregroundStyle(savedFilename != nil
                    ? AnyShapeStyle(.green) : AnyShapeStyle(.primary))
                .frame(width: 20)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Save warrior to library")
        .help(savedFilename.map { "Saved \($0) ✓" } ?? saveHelp)
        .fixedSize()
    }

    private var viewPicker: some View {
        Picker("Editor view", selection: $session.showAssembledView) {
            Text("Source").tag(false)
            Text("Assembled").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Assembled shows the canonical load-file form: explicit modifiers, resolved labels and expressions (⌘⌥A)")
    }

    private var saveHelp: String {
        if let url = currentSlot?.libraryFileURL {
            return "Update \(url.lastPathComponent) (⌘S)"
        }
        return "Save to your library (⌘S)"
    }

    private func saveCurrentWarrior() {
        do {
            let entry = try session.saveToLibrary(slot: tab)
            savedFilename = entry.id
            savedCaptionClear?.cancel()
            savedCaptionClear = Task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                savedFilename = nil
            }
        } catch {
            // This path has its own alert; keep the shared lastError banner
            // for menu saves only, so the error doesn't show twice.
            session.userLibrary.lastError = nil
            saveError = error.localizedDescription
        }
    }

    private func sourceBinding(for bufferID: UUID) -> Binding<String> {
        Binding(
            get: { session.slots.first { $0.bufferID == bufferID }?.source ?? "" },
            set: { newValue in
                guard let index = session.slots.firstIndex(where: { $0.bufferID == bufferID }) else { return }
                session.slots[index].source = newValue
            })
    }

    private var currentSlot: BattleSession.Slot? {
        session.slots.indices.contains(tab) ? session.slots[tab] : nil
    }

    private var currentDiagnostics: [AssemblyDiagnostic] {
        currentSlot?.diagnostics ?? []
    }

    private var assembledText: String {
        guard session.slots.indices.contains(tab) else { return "" }
        if session.slots[tab].isEdited {
            // Reflect the buffer, not the stale load, when previewing.
            let result = Assembler.assemble(
                session.slots[tab].source, config: session.config,
                warriorCount: session.slots.count)
            if let warrior = result.warrior {
                return LoadFile.text(for: warrior)
            }
            return "— fix assembly errors to see the assembled form —"
        }
        if let assembled = session.slots[tab].assembled {
            return LoadFile.text(for: assembled)
        }
        return "— not assembled yet; Load the battle first —"
    }
}
