/// Inspector per ui-spec §6: Cell (disassembly, provenance, watch, poke),
/// Warrior (status, process-count sparkline, P-space), Post-mortem (cause
/// chain with jumps). Poke lives here as an inline editor — double-clicking
/// a cell in the grid pins it and focuses this pane.

import SwiftUI
import CoreWarKit

public struct InspectorPane: View {
    @Bindable private var session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    private var tabs: some View {
        Picker("Inspector", selection: $session.inspectorTab) {
            Text("Cell").tag(BattleSession.InspectorTab.cell)
            Text("Watch").tag(BattleSession.InspectorTab.watch)
            Text("Warriors").tag(BattleSession.InspectorTab.warrior)
            Text("Why it died").tag(BattleSession.InspectorTab.postMortem)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    public var body: some View {
        VStack(spacing: 0) {
            // The native four-way control can require 370 pt before padding.
            // If it forces the vertical split wider, both panes get clipped.
            ViewThatFits(in: .horizontal) {
                tabs.fixedSize()
                tabs.controlSize(.small).fixedSize()
            }
            .padding(8)
            .help("Cell · Watch · Warriors · Why it died")
            Divider()
            ScrollView {
                switch session.inspectorTab {
                case .cell: CellInspector(session: session)
                case .warrior: WarriorInspector(session: session)
                case .watch: WatchInspector(session: session)
                case .postMortem: PostMortemInspector(session: session)
                }
            }
        }
    }
}

// MARK: - Cell

private struct CellInspector: View {
    @Bindable var session: BattleSession
    @State private var pokeText = ""
    @State private var draftBase: Instruction?
    @State private var draftAddress: Int?
    @State private var pokeError: String? = nil

    private var validPinnedCell: Int? {
        guard let address = session.pinnedCell, let engine = session.engine,
              address >= 0, address < engine.config.coreSize else { return nil }
        return address
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CellNavigator(session: session)
            if let address = validPinnedCell, let engine = session.engine {
                let instruction = engine.core[address]
                HStack {
                    Text("Cell \(address)")
                        .font(.headline)
                    Spacer()
                    Button {
                        session.toggleWatch(address)
                    } label: {
                        Image(systemName: session.watchedCells.contains(address)
                            ? "eye.fill" : "eye")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(session.watchedCells.contains(address)
                        ? "Stop watching cell \(address)" : "Watch cell \(address)")
                    .help("Watch writes to this cell (pauses the run when hit)")
                }

                Text(instruction.description)
                    .accessibilityLabel(instruction.spokenDescription)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

                provenanceRow(address)
                NearbyCells(session: session)

                Divider()

                Text("Edit cell (poke)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("MOV.I $0, $1", text: $pokeText)
                        .accessibilityLabel("Replacement instruction")
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit(applyPoke)
                    Button("Apply", action: applyPoke)
                        .disabled(draftBase != instruction || !(session.phase == .paused || session.phase == .loaded))
                }
                if draftBase != instruction {
                    Text("The cell changed while you were editing.")
                    Button("Use current instruction") { resetDraft() }
                    Button("Keep my edit") { draftBase = instruction }
                }
                if let pokeError {
                    Text(pokeError)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                Text("Poking branches the timeline: history before this moment stays scrubbable; the discarded future is re-run from here.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Select a cell or press ⌘G to enter its address.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 12)
            }
        }
        .padding(10)
        .onChange(of: validPinnedCell, initial: true) { _, _ in resetDraft() }
        .onChange(of: currentInstruction) { _, _ in
            if pokeText == draftBase?.description || draftBase == nil { resetDraft() }
        }
    }

    private var currentInstruction: Instruction? {
        guard let address = validPinnedCell else { return nil }
        return session.engine?.core[address]
    }

    private func resetDraft() {
        draftAddress = validPinnedCell
        draftBase = currentInstruction
        pokeText = draftBase?.description ?? ""
        pokeError = nil
    }

    @ViewBuilder
    private func provenanceRow(_ address: Int) -> some View {
        switch session.provenance(of: address) {
        case .write(let warrior, let cycle, let step):
            HStack(spacing: 6) {
                Circle()
                    .fill(Palette.warrior(warrior))
                    .frame(width: 8, height: 8)
                Text("last written by \(session.warriorNames[warrior]) at c\(cycle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Jump") {
                    session.seek(to: step + 1)
                }
                .font(.caption)
                .help("Scrub to the moment of that write")
            }
        case .poke(let cycle, let step):
            HStack(spacing: 6) {
                Image(systemName: "pencil.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("edited by you (poke) at c\(cycle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Jump") {
                    session.seek(to: step)
                }
                .font(.caption)
                .help("Scrub to the moment of that edit")
            }
        case nil:
            // Unwritten cell: its origin story. In-span cells name the
            // source line that produced them — the caption is true even
            // for edited buffers (it describes the LOAD); only the Show
            // button gates on the mapping still being current.
            if let site = session.sourceSite(of: address),
               session.warriorNames.indices.contains(site.warrior) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Palette.warrior(site.warrior))
                        .frame(width: 8, height: 8)
                    Text("original \(session.warriorNames[site.warrior]) code — from line \(site.line)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    // The trailing slot swaps state instead of disabling:
                    // macOS often shows no tooltip on a disabled control, so
                    // a greyed Show read as broken. Orange ties the hint to
                    // the edited-state family (roster label, editor banner).
                    if session.sourceMappingIsCurrent(site.warrior) {
                        Button("Show") {
                            session.revealSource(of: address)
                        }
                        .font(.caption)
                        .help("Reveal this instruction in the source editor")
                    } else {
                        Text("⌘R to re-sync")
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .help("Buffer edited since load — Reset (⌘R) reloads and re-syncs the mapping")
                    }
                }
            } else {
                Text(session.codeOrigin(of: address) != nil
                    ? "original code — unmodified"
                    : "untouched background")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func applyPoke() {
        guard let address = validPinnedCell, draftAddress == address,
              draftBase == currentInstruction, session.phase == .paused || session.phase == .loaded else { return }
        switch session.parseInstruction(pokeText) {
        case .success(let instruction):
            pokeError = nil
            session.poke(address: address, instruction: instruction)
            resetDraft()
        case .failure(let failure):
            pokeError = failure.message
        }
    }
}

// MARK: - Warriors

private struct WarriorInspector: View {
    @Bindable var session: BattleSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProcessSparkline(session: session)
                .frame(height: 64)

            ForEach(session.slots) { slot in
                let engine = session.engine
                let selected = session.selectedWarrior == slot.id
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        VStack(spacing: 1) {
                            Text("W\(slot.id + 1)").font(.caption.bold()).foregroundStyle(.white)
                            ProcessKey(warrior: slot.id)
                        }
                        .padding(4)
                        .background(Palette.coreBackground, in: RoundedRectangle(cornerRadius: 4))
                        Text(slot.displayName)
                            .font(.callout.weight(.semibold))
                        if let engine {
                            Text(engine.alive[slot.id] ? "alive" : "eliminated")
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        Spacer()
                        if let engine {
                            Text("\(engine.queues[slot.id].count) procs")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let assembled = slot.assembled {
                        if let author = assembled.metadata.author {
                            Text("by \(author)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let origin = assembled.metadata.origin {
                            Text(origin).font(.caption)
                        }
                        if let strategy = assembled.metadata.strategy {
                            Text(strategy)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                    LabeledContent("Pin load address") {
                        TextField("auto", text: pinBinding(slot.id))
                            .accessibilityLabel("Pin load address for W\(slot.id + 1) \(slot.displayName)")
                            .textFieldStyle(.roundedBorder)
                            .font(.caption.monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .help("Set the address for the next single battle. Leave blank for automatic placement. Matches ignore pins.")
                    }
                    .font(.caption)
                }
                .padding(6)
                .background(
                    selected ? Color.accentColor.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .onTapGesture {
                    session.selectedWarrior = slot.id
                    session.locateWarrior(slot.id)
                }
            }

            Spacer(minLength: 0)

            if session.config.pspaceEnabled, let engine = session.engine {
                Divider()
                Text("P-space")
                    .font(.caption.weight(.semibold))
                ForEach(session.slots) { slot in
                    let values = engine.pspaces[slot.id].prefix(16)
                    Text("\(slot.displayName): " + values.map(String.init).joined(separator: " ")
                        + (engine.pspaces[slot.id].count > 16 ? " …" : ""))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
    }

    private func pinBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                session.slots.indices.contains(index)
                    ? (session.slots[index].pinnedAddress.map(String.init) ?? "") : ""
            },
            set: { newValue in
                if session.slots.indices.contains(index) {
                    session.slots[index].pinnedAddress = Int(newValue)
                }
            })
    }
}

/// All warriors' process counts over the round, with a cursor at the viewed
/// cycle — the chart that narrates replicator-vs-bomber fights (ui-spec §10).
private struct ProcessKey: View {
    let warrior: Int
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 1))
            path.addLine(to: CGPoint(x: differentiate ? 32 : 20, y: 1))
        }
        .stroke(Palette.warrior(warrior), style: StrokeStyle(lineWidth: 2,
                dash: differentiate ? Palette.processDash(warrior) : []))
        .frame(width: differentiate ? 32 : 20, height: 2)
    }
}

struct ProcessSparkline: View {
    let session: BattleSession
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Capture values in the view body. A Canvas that reads a mutable
        // recorder only inside its drawing closure can keep the initial
        // placeholder even after the first sample arrives.
        let cycle = session.viewedCycle
        let series = session.recorder.procSeries
        let warriors = session.slots.indices
        Canvas { context, size in
            guard series.count > 1 else {
                context.draw(
                    Text("process counts appear as the fight runs")
                        .font(.caption).foregroundStyle(.white),
                    at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let maxCycle = max(1, series.last!.cycle)
            let maxCount = max(1, series.flatMap(\.counts).max() ?? 1)
            for warrior in warriors {
                var path = Path()
                for (index, sample) in series.enumerated() {
                    let x = size.width * CGFloat(sample.cycle) / CGFloat(maxCycle)
                    let count = warrior < sample.counts.count ? sample.counts[warrior] : 0
                    let y = size.height - 4 - (size.height - 10) * CGFloat(count) / CGFloat(maxCount)
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(Palette.warrior(warrior)),
                               style: StrokeStyle(lineWidth: contrast == .increased ? 2.5 : 1.5,
                                                  dash: differentiate ? Palette.processDash(warrior) : []))
            }
            // Viewed-cycle cursor.
            let cursorX = size.width * CGFloat(min(cycle, maxCycle)) / CGFloat(maxCycle)
            var cursor = Path()
            cursor.move(to: CGPoint(x: cursorX, y: 0))
            cursor.addLine(to: CGPoint(x: cursorX, y: size.height))
            context.stroke(cursor, with: .color(.white.opacity(0.85)), lineWidth: 1)
        }
        .background(Palette.coreBackground, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityRepresentation {
            Text(verbatim: session.processHistorySummary)
        }
        .help("Process count per warrior over the round; the cursor marks the viewed cycle")
    }
}

extension BattleSession {
    var processHistorySummary: String {
        guard let engine else { return "No process history" }
        let samples = recorder.procSeries
        var parts = ["Processes at cycle \(viewedCycle)"]
        for id in engine.queues.indices {
            let count = engine.queues[id].count
            let peak = samples.lazy.map { $0.counts[id] }.max() ?? count
            parts.append("W\(id + 1), \(count) live, sampled peak \(peak)")
        }
        return parts.joined(separator: ". ")
    }
}

// MARK: - Watch list

/// The debugger-style watch pane: every watched cell with its live contents
/// and provenance. Click a row to pin and flash the cell on the grid.
private struct WatchInspector: View {
    let session: BattleSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.watchedCells.isEmpty {
                Text("No watchpoints. Click a cell in the core, then toggle the eye in the Cell tab. Each watchpoint can pause the run when written (the default) or just monitor — toggle per row here. Watchpoints survive resets so you can watch a cell across re-runs.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 12)
            } else {
                HStack {
                    let armed = session.armedWatchCells.count
                    Text("\(session.watchedCells.count) watchpoint\(session.watchedCells.count == 1 ? "" : "s") · \(armed) pause\(armed == 1 ? "s" : "") the run")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear All") { session.clearWatchpoints() }
                        .font(.caption)
                }
                ForEach(session.watchedCells.sorted(), id: \.self) { address in
                    watchRow(address)
                }
            }
        }
        .padding(10)
    }

    @ViewBuilder
    private func watchRow(_ address: Int) -> some View {
        let instruction = session.engine.flatMap { engine in
            engine.core.indices.contains(address) ? engine.core[address] : nil
        }
        let provenance = session.provenance(of: address)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                session.revealCell(address)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(address)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .frame(width: 44, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(instruction?.description ?? "—")
                            .accessibilityLabel(instruction?.spokenDescription ?? "No instruction")
                            .font(.system(size: 12, design: .monospaced))
                        switch provenance {
                        case .write(let warrior, let cycle, _)
                            where session.warriorNames.indices.contains(warrior):
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Palette.warrior(warrior))
                                    .frame(width: 7, height: 7)
                                Text("written by \(session.warriorNames[warrior]) at c\(cycle)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        case .poke(let cycle, _):
                            Text("edited by you at c\(cycle)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        default:
                            Text(instruction == nil ? "no battle loaded" :
                                (session.originalCodeOwner(of: address) != nil ? "original code" : "untouched"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pin cell \(address)")
            .accessibilityValue(session.cellSummary(address))
            .accessibilityAddTraits(session.pinnedCell == address ? .isSelected : [])
            .help("Pin this cell on the board")
            Button {
                session.toggleWatchPause(address)
            } label: {
                Image(systemName: session.isWatchPausing(address)
                    ? "pause.circle.fill" : "pause.circle")
                    .foregroundStyle(session.isWatchPausing(address)
                        ? Color.primary : Color.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(session.isWatchPausing(address)
                ? "Monitor cell \(address) without pausing" : "Pause on writes to cell \(address)")
            .help(session.isWatchPausing(address)
                ? "Pauses the run when written — click to monitor only"
                : "Monitoring only — click to pause the run when written")
            Button {
                session.toggleWatch(address)
            } label: {
                Image(systemName: "eye.slash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove watchpoint at cell \(address)")
            .help("Remove this watchpoint")
        }
        .padding(6)
        .background(
            session.pinnedCell == address ? Color.accentColor.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Post-mortem

private struct PostMortemInspector: View {
    let session: BattleSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let pm = session.postMortem {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Palette.warrior(pm.warrior))
                        .frame(width: 9, height: 9)
                    Text("\(session.warriorNames[pm.warrior]) died at c\(pm.cycle)")
                        .font(.headline)
                }
                Text(pm.cause == .executedDAT
                    ? "Executed DAT at cell \(pm.fatalPC)."
                    : "Divided by zero at cell \(pm.fatalPC).")
                    .font(.callout)

                if let plantedBy = pm.plantedBy, pm.plantedStep != nil,
                   session.warriorNames.indices.contains(plantedBy) {
                    Text("The fatal cell was last written by \(session.warriorNames[plantedBy]).")
                        .font(.callout)
                } else if pm.pokedStep != nil {
                    Text("The fatal instruction was your poke — an edit, not an enemy bomb.")
                        .font(.callout)
                } else if let owner = session.originalCodeOwner(of: pm.fatalPC) {
                    Text(owner == pm.warrior
                        ? "The fatal instruction was its own original code — nobody bombed it."
                        : "The fatal instruction was \(session.warriorNames.indices.contains(owner) ? session.warriorNames[owner] : "another warrior")'s original, unmodified code.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text("It executed the background DAT.F $0, $0 in untouched core.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if let hijack = hijackDescription(pm) {
                    Text(hijack)
                        .font(.callout)
                }

                HStack(spacing: 10) {
                    Button("Jump to the kill") { session.jumpToKill() }
                    Button("Jump to the plant") { session.jumpToPlant() }
                        .disabled(pm.plantedStep == nil && pm.pokedStep == nil)
                }
                .font(.callout)

                if pm.hijackPC != nil {
                    Button("Jump to the hijack") { session.jumpToHijack() }
                        .font(.callout)
                }

                Divider()
                Text("Final trail (last executed cells)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(pm.trail.map(String.init).joined(separator: " → "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("When a warrior dies, its cause of death appears here.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 12)
            }
        }
        .padding(10)
    }

    /// The control-flow-hijack sentence: how the victim was STEERED to the
    /// fatal cell, when the previously executed cell had been rewritten.
    private func hijackDescription(_ pm: BattleSession.PostMortem) -> String? {
        guard let hijackPC = pm.hijackPC, let instruction = pm.hijackInstruction else {
            return nil
        }
        if let by = pm.hijackedBy {
            if by == pm.warrior {
                return "It last wrote to cell \(hijackPC). Executing \(instruction) there queued cell \(pm.fatalPC)."
            }
            let name = session.warriorNames.indices.contains(by)
                ? session.warriorNames[by] : "another warrior"
            return "\(name) last wrote to cell \(hijackPC). Executing \(instruction) there queued cell \(pm.fatalPC)."
        }
        if pm.hijackPokedStep != nil {
            return "Your poke had left \(instruction) at cell \(hijackPC) — your edit sent it to cell \(pm.fatalPC)."
        }
        return nil
    }
}
