/// The Library window (ui-spec v0.3): the app's reference shelf — scenarios,
/// the classic-warrior curriculum, template generators, and the field guide —
/// in a master–detail layout with the width the annotated content deserves.
/// Load actions mutate the shared session, select the receiving slot, and
/// bring the main window back to front so bare-key transport keeps working.

import SwiftUI
import AppKit
import Combine
import CoreWarKit

// MARK: - Window plumbing

public enum LibraryWindowID {
    public static let id = "library"
}

/// Re-key the main (battle) window after a Load action: feedback plus
/// restoring bare-key transport ownership (the panel's hardening rule).
@MainActor
func focusMainWindow(_ openWindow: OpenWindowAction) {
    // Closed WindowGroup windows can linger in NSApp.windows; prefer a live
    // (visible or miniaturized) battle window over resurrecting a closed one.
    let mains = NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }
    if let live = mains.first(where: { $0.isVisible || $0.isMiniaturized }) {
        if live.isMiniaturized { live.deminiaturize(nil) }
        live.makeKeyAndOrderFront(nil)
        return
    }
    openWindow(id: "main")
}

/// Menu listing destinations for a piece of curated/generated source.
/// `fileURL` carries user-library provenance into the slot; curated and
/// generated sources leave it nil, which deliberately clears any provenance
/// the slot had (⌘S must never overwrite a file with a classic).
struct LoadIntoMenu: View {
    @Environment(\.openWindow) private var openWindow
    let session: BattleSession
    let label: String
    var fileURL: URL? = nil
    let source: () -> String?

    var body: some View {
        Menu(label) {
            ForEach(Array(session.slots.enumerated()), id: \.offset) { index, slot in
                Button("→ W\(index + 1)  \(slot.displayName)") {
                    if let source = source() {
                        session.loadSource(source, intoSlot: index, from: fileURL)
                        focusMainWindow(openWindow)
                    }
                }
            }
            if session.canAddWarrior {
                Button("→ new warrior slot") {
                    if let source = source() {
                        session.addWarrior(source: source, from: fileURL)
                        focusMainWindow(openWindow)
                    }
                }
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

// MARK: - The window

private enum LibraryItem: Hashable {
    case scenario(String)
    case classic(String)
    case template(TemplateKind)
    /// A user-library file, identified by filename.
    case user(String)
    case guide(GuidePage)
}

private enum TemplateKind: String, CaseIterable, Hashable {
    case bomber = "Bomber"
    case scanner = "Scanner"
    case replicator = "Replicator"
    case impRing = "Imp Ring x3"
}

/// Field Guide pages — Draft v1 of the Help, in its order (docs/help.md is
/// the source text; keep the two in step). Internal (not private) so tests
/// can reach the pages.
enum GuidePage: String, CaseIterable, Hashable {
    case whatIs = "What is Core War?"
    case quickStart = "Quick start"
    case window = "The window"
    case controls = "Controls & keys"
    case reading = "Reading the core view"
    case timeTravel = "Time travel"
    case inspecting = "Inspecting & intervening"
    case matches = "Matches & P-space"
    case rules = "How battles are decided"
    case tips = "Tips"
    case dewdney = "Reading Dewdney (1984)"
    case about = "About"
}

public struct LibraryWindowView: View {
    private let session: BattleSession
    @Environment(\.openWindow) private var openWindow
    @State private var selection: LibraryItem? = .scenario(Library.scenarios[0].id)
    // Template knobs live here so they survive switching categories.
    @State private var bomberStep = 4
    @State private var bomberSPL = false
    @State private var scannerStride = 7
    @State private var replicatorHop = 1361

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Field guide") {
                    ForEach(GuidePage.allCases, id: \.self) { page in
                        Text(page.rawValue).tag(LibraryItem.guide(page))
                    }
                }
                Section("Scenarios") {
                    ForEach(Library.scenarios) { scenario in
                        Text(scenario.title).tag(LibraryItem.scenario(scenario.id))
                    }
                }
                Section("The curriculum") {
                    ForEach(Library.entries) { entry in
                        HStack(spacing: 6) {
                            Text(entry.name)
                            Spacer()
                            Text(entry.archetype)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .tag(LibraryItem.classic(entry.id))
                    }
                }
                Section("Templates") {
                    ForEach(TemplateKind.allCases, id: \.self) { kind in
                        Text(kind.rawValue).tag(LibraryItem.template(kind))
                    }
                }
                Section("My Warriors") {
                    if session.userLibrary.entries.isEmpty {
                        Text("Nothing yet — press ⌘S in the editor to save a warrior here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(session.userLibrary.entries) { entry in
                            HStack(spacing: 6) {
                                Text(entry.name)
                                Spacer()
                                if let label = entry.dialect?.badgeLabel {
                                    Text(label)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(LibraryItem.user(entry.id))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 195)
        } detail: {
            ScrollView {
                detailView
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .toolbar {
            Button {
                Task { await RedcodePanels.importFiles(into: session, openWindow: openWindow) }
            } label: {
                Label("Import Redcode…", systemImage: "square.and.arrow.down")
            }
            .help("Copy .red files into My Warriors (⌘O)")
        }
        .onAppear {
            session.userLibrary.refresh()
            consumeGuideRequest()
            consumeImportRequest()
        }
        .onChange(of: session.importedWarriorID) { _, _ in consumeImportRequest() }
        // Finder-side edits/deletes surface on re-activation — the moment
        // the user comes back from editing a .red file elsewhere.
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in
            session.userLibrary.refresh()
        }
        .onChange(of: session.guideRequested) { _, requested in
            if requested { consumeGuideRequest() }
        }
    }

    private func consumeImportRequest() {
        guard let id = session.importedWarriorID else { return }
        selection = .user(id)
        session.importedWarriorID = nil
    }

    /// The Help menu (⌘?) lands here: jump to the Field Guide's first page.
    private func consumeGuideRequest() {
        guard session.guideRequested else { return }
        selection = .guide(.whatIs)
        session.guideRequested = false
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .scenario(let id):
            if let scenario = Library.scenarios.first(where: { $0.id == id }) {
                ScenarioDetail(session: session, scenario: scenario)
            }
        case .classic(let id):
            if let entry = Library.entry(id) {
                ClassicDetail(session: session, entry: entry)
            }
        case .template(let kind):
            TemplateDetail(
                session: session, kind: kind,
                bomberStep: $bomberStep, bomberSPL: $bomberSPL,
                scannerStride: $scannerStride, replicatorHop: $replicatorHop)
        case .user(let filename):
            if let entry = session.userLibrary.entries.first(where: { $0.id == filename }) {
                UserWarriorDetail(session: session, entry: entry)
            } else {
                // Trashed or Finder-deleted while selected.
                Text("This file is no longer in the library folder.")
                    .foregroundStyle(.secondary)
            }
        case .guide(let page):
            GuideDetail(session: session, page: page)
        case nil:
            Text("Select an item").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Details

private struct SourceBlock: View {
    let source: String

    var body: some View {
        Text(source)
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ScenarioDetail: View {
    @Environment(\.openWindow) private var openWindow
    let session: BattleSession
    let scenario: Scenario

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(scenario.title).font(.title2.bold())
            Text(scenario.blurb)
            HStack(spacing: 8) {
                ForEach(scenario.warriorIDs, id: \.self) { id in
                    if let entry = Library.entry(id) {
                        Text(entry.name)
                            .font(.callout.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }
                Text("seed \(scenario.seed)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Button("Load this battle · Standard, random placement") {
                session.applyScenario(scenario)
                focusMainWindow(openWindow)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct ClassicDetail: View {
    @Environment(\.openWindow) private var openWindow
    let session: BattleSession
    let entry: LibraryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(entry.name).font(.title2.bold())
                Text(entry.archetype)
                    .font(.caption)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.1), in: Capsule())
                    .foregroundStyle(.secondary)
                Spacer()
                LoadIntoMenu(session: session, label: "Load into…") { entry.source }
            }
            let metadata = Assembler.scanMetadata(entry.source)
            if let origin = metadata.origin {
                Text(origin).font(.callout)
            }
            Text(entry.whatToWatch)
                .foregroundStyle(.secondary)
            if let requires = entry.requires {
                Label(requires, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
            if let opponentID = entry.suggestedOpponentID,
               let opponent = Library.entry(opponentID) {
                Button("Fight \(opponent.name) — load both") {
                    session.loadPair(entry, opponent)
                    focusMainWindow(openWindow)
                }
            }
            SourceBlock(source: entry.source)
        }
    }
}

/// A saved .red file from My Warriors with metadata, preview, and the
/// file actions. Loading passes the file URL through as provenance, so ⌘S
/// on the receiving slot updates this same file.
private struct UserWarriorDetail: View {
    let session: BattleSession
    let entry: UserLibrary.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(entry.name).font(.title2.bold())
                if let dialect = entry.dialect, dialect.badgeLabel != nil {
                    Text(dialect.displayName)
                        .font(.caption)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.1), in: Capsule())
                        .foregroundStyle(.secondary)
                        .help(dialect.badgeHelp ?? "")
                }
                Spacer()
                LoadIntoMenu(session: session, label: "Load into…", fileURL: entry.url) {
                    entry.source
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                if let author = entry.author, !author.isEmpty {
                    Text("by \(author)")
                        .foregroundStyle(.secondary)
                }
                if let origin = Assembler.scanMetadata(entry.source).origin {
                    Text(origin).font(.callout)
                }
                Text("\(entry.id) · modified \(entry.modified.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let strategy = entry.strategy, !strategy.isEmpty {
                Text(strategy)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            SourceBlock(source: entry.source)
            HStack(spacing: 12) {
                Button("Export…") {
                    RedcodePanels.export(entry.source, suggestedName: entry.id, library: session.userLibrary)
                }
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                }
                // Trash, never delete — the Trash is the undo.
                Button("Move to Trash", role: .destructive) {
                    session.userLibrary.trash(entry)
                }
            }
            if let error = session.userLibrary.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
        }
    }
}

private struct TemplateDetail: View {
    let session: BattleSession
    let kind: TemplateKind
    @Binding var bomberStep: Int
    @Binding var bomberSPL: Bool
    @Binding var scannerStride: Int
    @Binding var replicatorHop: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(kind.rawValue).font(.title2.bold())
                Spacer()
                if let source = generated {
                    LoadIntoMenu(session: session, label: "Load into…") { source }
                }
            }
            knobs
            if let source = generated {
                SourceBlock(source: source)
            } else {
                Label("No integer ring spacing exists for a core size divisible by 3.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder
    private var knobs: some View {
        switch kind {
        case .bomber:
            Stepper("Stride: \(bomberStep)", value: $bomberStep, in: 2...800)
            Toggle("SPL stun bombs (capture instead of kill)", isOn: $bomberSPL)
            Text("Strides coprime to the core size eventually cover every cell; strides sharing a factor tile only part of it. Try 4 vs 5 on the standard core and watch the pattern.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .scanner:
            Stepper("Stride: \(scannerStride)", value: $scannerStride, in: 2...400)
            Text("This scanner writes DAT wherever it reads a nonzero B-field. It can hit data and skip a working instruction. Try it against Mice.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .replicator:
            Stepper("Hop: \(replicatorHop)", value: $replicatorHop, in: 20...7900, step: 20)
            Text("Each copy spawns a child and shifts the next copy further out. Population is armour — watch the process sparkline.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .impRing:
            Text("Spacing is computed for the current core size (\(session.config.coreSize)): three heads S apart with 3·S ≡ 1 (mod CORESIZE), each paving the path of the head behind it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var generated: String? {
        switch kind {
        case .bomber: Library.bomberTemplate(step: bomberStep, splBombs: bomberSPL)
        case .scanner: Library.scannerTemplate(stride: scannerStride)
        case .replicator: Library.replicatorTemplate(hop: replicatorHop)
        case .impRing: Library.impRingTemplate(coreSize: session.config.coreSize)
        }
    }
}

struct GuideDetail: View {
    @Environment(\.openWindow) private var openWindow
    let session: BattleSession
    let page: GuidePage

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(page.rawValue).font(.title2.bold())
            if page == .quickStart {
                Button("Dwarf vs Imp · Five-minute lesson", systemImage: "graduationcap.fill") {
                    openWindow(id: IntroLessonView.windowID)
                }
                Button("1. Why does Dwarf miss?", systemImage: "circle.hexagongrid") {
                    openWindow(id: DwarfLessonView.windowID)
                }
                Button("2. Can an Imp be everywhere at once?", systemImage: "person.2") {
                    openWindow(id: ImpLessonView.windowID)
                }
                Button("3. How does Seeker find Mice?", systemImage: "magnifyingglass") {
                    openWindow(id: SeekerLessonView.windowID)
                }
                Button("4. Why does Gemini drift?", systemImage: "doc.on.doc") {
                    openWindow(id: GeminiLessonView.windowID)
                }
                Button("5. How does Fang trap an Imp?", systemImage: "arrow.triangle.branch") {
                    openWindow(id: FangLessonView.windowID)
                }
                Button("6. How do three Imps form a ring?", systemImage: "circle.dotted") {
                    openWindow(id: RingLessonView.windowID)
                }
                Button("7. Can one hit stop all three Imps?", systemImage: "scope") {
                    openWindow(id: HitLessonView.windowID)
                }
                Button("8. Can one bit win four rounds?", systemImage: "memorychip") {
                    openWindow(id: BitLessonView.windowID)
                }
            }
            if page == .dewdney {
                // The one page with real layout (translation table + code).
                DewdneyGuideView(session: session)
            } else {
                Text(content)
                    .font(.callout)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }
        }
    }

    private var content: String {
        switch page {
        case .whatIs:
            """
            Core War is a programming game from A. K. Dewdney's 1984 Scientific \
            American columns. Warriors — tiny programs written in an assembly \
            language called Redcode — are loaded into a shared ring of memory \
            (the core) and take turns executing. They fight by overwriting each \
            other: a process dies when it executes a DAT instruction (or divides \
            by zero), and a warrior dies when its last process dies. Last warrior \
            standing wins; survivors at the cycle limit tie.

            This app is a laboratory for learning Core War by doing: write \
            warriors, watch battles cell by cell, rewind time, and interrogate \
            every death.
            """
        case .quickStart:
            """
            Press ⌘⇧I to predict Imp’s move, find the fatal write and change \
            one digit in Dwarf. The lesson uses a separate practice battle.

            In free play, the first battle is Dwarf vs Imp, paused at cycle 0.

            1. Press Space to run, `.` to step one instruction.
            2. Watch the decode line under the core narrate each instruction \
            with its resolved addresses.
            3. Click any cell to inspect it. Click a warrior in the roster to \
            select it everywhere.
            4. Edit either warrior's code in the right-hand editor, then press \
            ⌘R — the battle reloads with your change, same seed, in under a \
            second. That loop is the whole point.
            """
        case .window:
            """
            Left sidebar — setup and status. Battle presets (Standard 8000-cell \
            core, Tiny 800, Nano 80), placement mode, seed, pause conditions, \
            the P-space toggle, Match controls, and the warrior roster (up to \
            eight, each with its colour, live process count, and alive dot; drag \
            rows to reorder — position defines turn order, colour, and ⌘-number). \
            Everything here applies at the next Load/Reset.

            Centre — the battle. Transport bar, the core grid, ownership strip, \
            timeline scrubber, decode line.

            Right — editor and inspector. The selected warrior's source \
            (syntax-highlighted, errors underlined as you type; toggle \
            Source/Assembled with ⌘⌥A to see the canonical load-file form), and \
            below it the inspector (Cell / Warriors / Post-mortem).

            The Library window (⌘⇧L) — scenarios, the seven annotated classics, \
            template generators with knobs, and this Field Guide. Loading from \
            the Library drops ordinary editable Redcode into a warrior slot and \
            returns you to the battle. ⌘N starts a warrior from scratch; ⌘S \
            saves the selected warrior as a plain .red file in \
            My Warriors, listed here in the Library. Use File → Import \
            Redcode to copy .red files here and File → Export Warrior to \
            share the current editor text. The sandboxed app can copy your \
            old workspace and library via File → Import Earlier Setup.

            ⌘⇧F clears the side panels for pure battle viewing.

            The app remembers this whole setup — roster, buffers, config, \
            seed, and preferences — and reopens it fresh at cycle 0 on the \
            next launch.
            """
        case .controls:
            """
            The core view owns the bare keys — click it once, then:

            Space — run / pause
            . or → — step one instruction
            , or ← — step backwards
            > — finish this cycle or stop at a pause condition
            [ and ] — speed down / up
            ⌘R — load the current editor buffers with the current settings
            ⌘⇧R — new seed
            ⌘⏎ — run to the end
            ⌘1–⌘8 — select warrior directly
            ⌘⇧] / ⌘⇧[ — next / previous warrior
            ⌘⇧L — Library window
            ⌘⇧I — Dwarf vs Imp lesson
            ⌘G — Go to Cell
            ⌘[ / ⌘] — previous / next cell
            ⌥⌘B / ⌥⌘T — focus the board / recorded timeline
            ⌘⌥A — Source/Assembled toggle
            ⌘⌥R — grid / ring view

            The speed slider runs from 1 instruction/second to Max (unthrottled). \
            The flag menu in the transport bar holds pause conditions: pause on \
            elimination (on by default), stasis detection, and watchpoint clearing.
            """
        case .reading:
            """
            Each cell takes the colour of the last warrior to write there. \
            Your edits appear grey until a warrior writes again. The thin strip \
            above the timeline shows each warrior's share of the core.

            Reduce Motion removes pulses and flashes. Increase Contrast makes \
            the trails brighter. Differentiate Without Colour adds W numbers \
            and cell counts, marks ownership on the grid and pairs each \
            process graph with a matching line pattern. Use ⌘G for the exact \
            owner at any scale.

            White-cored dots are processes; the white-haloed dot is next to \
            execute. \
            Coincident processes (it happens — see the imp endgames under How \
            battles are decided) fan out side by side. Coloured outlines are \
            reads — scanner sweeps shimmer. Red flashes are process deaths. \
            Yellow brackets are your watchpoints; the white outline is the \
            inspected cell.

            While stepping, lines connect the executing cell to its resolved A \
            and B operands — the addressing modes drawn spatially, matching the \
            decode line's text below.

            On Tiny cores, owned cells show opcode glyphs (✕ DAT, ▸ MOV, ⑂ SPL, \
            ↑ jumps). At large sizes, Nano shows the opcode, modifier and both values.

            Ring view (⌘⌥R): the same cells laid out on one closed circle — \
            address 0 at 12 o'clock, addresses running clockwise. The torus \
            is no longer a metaphor: an imp crossing the wrap just keeps \
            walking, and operand lines become straight chords across the \
            disc. Nano shows individual beads; on Tiny and Standard, cells \
            render as radial stripes of a thick annulus — an aggregate view \
            of trails and coverage (clicking is approximate on Standard; the \
            grid remains the precision-picking layout).

            Can't find a warrior? Click its roster row (or press its ⌘number): \
            rings pulse at every one of its processes.
            """
        case .timeTravel:
            """
            Focus the timeline and use the left and right arrows to review \
            one recorded instruction at a time.

            The sandbox records up to 1,500,000 steps. Drag the scrubber to any \
            moment — ownership, processes, everything re-materialises. Ticks \
            mark eliminations (in the victim's colour); diamonds mark pokes.

            Because the simulation is deterministic, resuming from anywhere \
            replays the identical future: scrub back and press play to rewatch. \
            Step backwards with `,`.
            """
        case .inspecting:
            """
            Press ⌘G to pause, type a cell address and press Return. Previous \
            and Next wrap around the core. Choose a nearby row to inspect its \
            instruction and last writer.

            Cell tab: disassembly, provenance ("last written by Dwarf at \
            c1,204") with a Jump button to that moment, a watch toggle (pauses \
            the run when anyone writes the cell), and the poke editor — rewrite \
            any cell in place while paused. Poking branches the timeline: \
            history before the edit stays scrubbable; the future re-runs from \
            your change. Unwritten cells inside a warrior's load span also \
            name the source line that produced them — Show reveals it in the \
            editor, and the editor's caret lights up its cell on the grid in \
            return (both stand down if the buffer has been edited since the \
            load).

            Warriors tab: status, metadata, the process-count sparkline (the \
            chart that narrates replicator fights), P-space contents, and \
            per-warrior placement pins for controlled experiments (deliberate \
            overlap is allowed — the app warns and proceeds).

            An EQU definition expands before arithmetic. With dist EQU 2+3, \
            the operand #2*dist means #2*2+3, which gives 7. Write dist EQU \
            (2+3) to get 10.

            Try these three lines in a new warrior, then choose Assembled.

            i FOR 3
            cell&i DAT #i, #CURLINE
            ROF

            The counter starts at 1. CURLINE starts at 0 and counts earlier \
            instructions. The labels become cell01, cell02 and cell03. \
            Change 3 to 4 to add a cell. A zero count skips the block. \
            The battle’s length limit still applies.

            After an elimination, Why it died shows the cause, the \
            victim's final trail, who last wrote to the fatal cell — and, \
            when the victim was steered into its death by an overwritten \
            cell (a control-flow hijack), who rewrote that cell — with Jump \
            to the kill, Jump to the plant, and Jump to the hijack.
            """
        case .matches:
            """
            Matches compare several starting positions. Address pins apply \
            only to single battles. Choose the number of rounds and press \
            Run Match. The first mover rotates. Each round has its own seed. \
            Click any round chip to replay that exact \
            round in the sandbox — same placements, first mover, and P-space, \
            using the code as it was when the match ran — with full time travel.

            P-space (toggle in the Battle section) is per-warrior memory that \
            persists between rounds: STP writes it, LDP reads it, and cell 0 \
            holds the previous round's result — the number of survivors if the \
            warrior lived, 0 if it died, and CORESIZE−1 in round one, meaning \
            "no previous result". It is how a warrior notices it lost and \
            switches strategy next round.
            """
        case .rules:
            """
            Each cycle, every living warrior executes one instruction from its \
            process queue. SPL forks a new process; processes share the \
            warrior's one-instruction-per-cycle budget, so population buys \
            resilience, not speed. Executing DAT or dividing by zero kills the \
            process; an empty queue eliminates the warrior. Draws happen at the \
            cycle limit — or earlier if stasis detection proves the battle \
            state repeats exactly, which is a mathematical guarantee of a tie \
            (the banner explains, with a per-warrior report of who is really \
            executing whose code).

            The proof has a softer companion: when every surviving army is \
            saturated at the process cap and nothing has died for 5,000 \
            cycles, an advisory stalemate hint notes that the fight is almost \
            certainly headed for the tie — a heuristic, not a proof (a \
            scanner can still land a lucky bomb), so the round keeps running; \
            dismiss it or fast-forward with ⌘⏎.

            Imp endgames. A process that executes the Imp's MOV.I $0, $1 \
            starts copying it too. If two surviving warriors keep copying \
            without interruption until the cycle limit, they tie.

            Tandem at distance — two imps chasing a fixed gap apart, painting \
            the ring in two colours. Gap-one tandem — the trailing imp repaints \
            every cell one cycle after the leader: the leader's colour is \
            nearly invisible (the locate pulse exists for exactly this). \
            Perfect lockstep — converter and converted riding the same cell, \
            markers fanned side by side.
            """
        case .tips:
            """
            To repeat a battle, keep the source, warrior order, rules, \
            placement mode, pins and seed together. For a match, click its \
            round chip to retrieve the first mover and incoming P-space too. \
            Rewatch rewinds that timeline. Reset loads your current edits.

            Templates are the lab bench: change one knob (a bomber's stride, \
            say 4 vs 5) and fight the same opponent to see why the parameter \
            matters.

            Warriors that only exist in b-field-zero cells are invisible to \
            B-scanners — try hiding from Seeker.

            Reading order for the curriculum: Imp → Dwarf → Gemini → Mice → \
            Seeker → Fang → Imp Ring. Each annotation says what to watch.
            """
        case .dewdney:
            ""  // Rendered by DewdneyGuideView; kept for exhaustiveness.
        case .about:
            """
            Built as a personal learning tool. Engine semantics follow the \
            ICWS'94 draft standard (with ICWS'88 and Dewdney 1984 assembler \
            modes), verified empirically against pMARS 0.9.2 and 0.9.4. Core \
            War was developed by A. K. Dewdney and David Jones. Each example \
            credits the teaching edition under ;author and describes its \
            historical source or design under ;origin.
            """
        }
    }
}

/// The 1984→'94 translation key (docs/help.md "Reading Dewdney" is the
/// source text; keep the two in step). The Armchair Universe and the
/// 1984–85 Scientific American columns speak the dialect on the left.
private struct DewdneyGuideView: View {
    let session: BattleSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            para("""
            The Armchair Universe and Dewdney's 1984–85 Scientific American \
            columns use an earlier, smaller Redcode than this app's ICWS'94. \
            Most differences are cosmetic; three are traps. This table is the \
            key for typing book listings into a modern warrior slot.
            """)

            translationTable

            Text("The CMP trap").font(.headline)
            para("""
            1984 CMP skips the next instruction when its operands are NOT \
            equal — today's SNE. ICWS'88 flipped the polarity to skip-on-equal, \
            and '94 renamed that flipped op SEQ. A book CMP typed into a '94 \
            warrior therefore skips exactly when you expect it not to — the \
            classic way a ported Gemini dies in its second generation.
            """)

            Text("Whole words vs fields").font(.headline)
            para("""
            1984 arithmetic changed an entire memory word at once; '94 works \
            on the A- and B-fields an instruction's modifier selects. The two \
            agree whenever the target is a DAT (its other fields are zero) — \
            which covers nearly every book listing. They part company when \
            ADD or SUB lands on a live instruction: 1984 would scramble its \
            opcode too. This app stays field-wise.
            """)

            Text("Three Marks — when does CMP skip?").font(.headline)
            para("""
            Run this five-cell experiment on its own. Before you step, predict how \
            often MOV will write 37. The DAT at offset 3 holds a pointer. Its \
            first target is 3 + 9 = 12 cells from the start.
            """)
            SourceBlock(source: Library.threeMarksSource)
            LoadIntoMenu(session: session, label: "Try this example") { Library.threeMarksSource }
            para("""
            Each ADD advances the pointer by eight. In the 1984 dialect, CMP \
            skips DAT while the pointer differs from 33. JMP sends you back to \
            MOV. After writes at offsets 12, 20 and 28, the pointer reaches 33. \
            The process executes DAT and stops.
            """)
            Text("Change just the header").font(.headline)
            para("""
            Replace ;redcode-84 with ;redcode-94 and reassemble. Now CMP skips \
            on equality. The process stops after just one mark. To get all three \
            in the modern dialect, use SNE.B to compare the B-fields instead.
            """)
            SourceBlock(source: Library.threeMarksTranslation)

            Text("Writing book Redcode directly").font(.headline)
            para("""
            Put ;redcode-84 on the first line and separate two operands \
            with a comma. This adapter accepts CMP, DJZ and JMG, with #, \
            bare and @ addressing. It rejects explicit modifiers. Execution \
            still uses this app's field-based engine. DJZ and JMG are local \
            extensions with no direct pMARS opcode.
            """)
        }
    }

    private func para(_ text: String) -> GuideProse {
        GuideProse(text)
    }

    private var translationTable: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 5) {
            GridRow {
                Text("1984 (as printed)").font(.caption.bold())
                Text("ICWS'94").font(.caption.bold())
                Text("Notes").font(.caption.bold())
            }
            Divider()
            row("MOV A B", "MOV", "A direct MOV copies the cell. Here MOV #n, t replaces only the target’s B-field. A JMP stays a JMP.")
            row("ADD A B", "ADD", "Adds into B. (Whole-word in 1984 — see below.)")
            row("SUB A B", "SUB", "As ADD.")
            row("JMP A", "JMP", "Unchanged (single operand).")
            row("JMZ A B", "JMZ", "Same polarity: jump to A if B is zero.")
            row("JMG A B", "JMN", "The column says \"greater than zero\", but values are stored unsigned — read it as non-zero.")
            row("DJZ A B", "—", "Decrement B, jump to A on zero: a DJN with the test inverted. Hand-port as SUB #1, c then JMZ t, c (two instructions — the atomic decrement-and-test is lost).")
            row("CMP A B", "SNE", "Skips when UNEQUAL — the trap; see below.")
            row("DAT B", "DAT", "One operand; executing it kills the process.")
            row("SPL A", "SPL", "Arrives in the March 1985 chapter; same meaning as today.")
            row("#  n  @", "#  $  @", "Bare numbers are direct (PC-relative); @ is B-field indirect. No < predecrement and no .AB-style modifiers — both arrived with ICWS'86/'88.")
        }
    }

    private func row(_ old: String, _ new: String, _ note: String) -> GridRow<some View> {
        GridRow(alignment: .firstTextBaseline) {
            Text(old).font(.system(size: 12, design: .monospaced))
            Text(new).font(.system(size: 12, design: .monospaced))
            GuideProse(note).font(.callout)
        }
    }
}

/// Body text with the guide pages' shared styling; wraps inside Grid cells.
private struct GuideProse: View {
    let string: String
    init(_ string: String) { self.string = string }
    var body: some View {
        Text(string)
            .font(.callout)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
