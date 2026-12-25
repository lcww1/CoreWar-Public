/// Sidebar per ui-spec §8: battle config presets, seed, and the warrior
/// roster with live process counts. Custom config fields and manual
/// placement arrive in M3.

import SwiftUI
import CoreWarKit

public struct SidebarView: View {
    @Bindable private var session: BattleSession
    @Environment(\.openWindow) private var openWindow
    @AppStorage("dismissedMigrationOffer") private var dismissedMigrationOffer = false
    /// Slot id currently targeted by a reorder drag (-1 = end of list).
    @State private var dropTarget: Int? = nil

    public init(session: BattleSession) {
        self.session = session
    }

    /// Decode our drag payload ("corewar-warrior-N"); reject foreign drops.
    private func draggedIndex(_ items: [String]) -> Int? {
        guard let payload = items.first,
              payload.hasPrefix("corewar-warrior-"),
              let index = Int(payload.dropFirst("corewar-warrior-".count))
        else { return nil }
        return index
    }

    private enum Preset: String, CaseIterable {
        case standard = "Standard"
        case tiny = "Tiny"
        case nano = "Nano"

        var config: BattleConfig {
            switch self {
            case .standard: .standard
            case .tiny: .tiny
            case .nano: .nano
            }
        }
    }

    public var body: some View {
        Form {
            Section {
                Button("Dwarf vs Imp · 5 min", systemImage: "graduationcap.fill") {
                    openWindow(id: IntroLessonView.windowID)
                }
                .help("Open the five-minute lesson in a separate window (⌘⇧I)")
            }
            if session.isContainerSession && !dismissedMigrationOffer {
                Section {
                    Text("Used Core War before?").font(.headline)
                    Button("Import Earlier Setup…") {
                        dismissedMigrationOffer = true
                        openWindow(id: MigrationView.windowID)
                    }
                    Button("Maybe Later") { dismissedMigrationOffer = true }
                        .buttonStyle(.link)
                        .help("You can import later from the File menu.")
                }
            }
            Section("Battle") {
                labeledSegments("Preset") {
                    Picker("Preset", selection: presetBinding) {
                        ForEach(Preset.allCases, id: \.self) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                }

                labeledSegments("Placement") {
                    Picker("Placement", selection: placementBinding) {
                        Text("Random").tag(PlacementMode.random)
                        Text("W1 @ 0").tag(PlacementMode.canonical)
                    }
                    .help("Random places every warrior anywhere; W1 @ 0 is the canonical pMARS convention (first warrior pinned to address 0). Outcome odds are identical — only relative offsets matter on the ring.")
                }

                VStack(spacing: 8) {
                    LabeledContent("Core size", value: "\(session.config.coreSize)")
                    LabeledContent("Max cycles", value: "\(session.config.maxCycles)")
                    LabeledContent("Max processes", value: "\(session.config.maxProcesses)")
                }
                .accessibilityRepresentation {
                    Text("Core size \(session.config.coreSize) cells. Cycle limit \(session.config.maxCycles). Process limit \(session.config.maxProcesses).")
                }

                LabeledContent("Seed") {
                    TextField("seed", text: seedBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .labelsHidden()
                        .frame(maxWidth: 150)
                        .help("Placement seed for a single battle, or master seed for a match. Keep the code, order, rules and pins the same to repeat a battle.")
                }

                LabeledContent("Pause at cycle") {
                    TextField("off", text: pauseCycleBinding)
                        .accessibilityLabel("Pause at cycle")
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .labelsHidden()
                        .frame(maxWidth: 90)
                        .help("Pause the run when this cycle is reached (blank = off)")
                }

                Toggle("P-space (LDP/STP)", isOn: pspaceBinding)
                    .font(.callout)
                    .help("Persistent per-warrior memory across match rounds; cell 0 reports the previous round's result. Off = LDP/STP are assembly errors.")

                Button {
                    session.loadBattle()
                } label: {
                    Label("Load / Reset", systemImage: "arrow.down.to.line")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Load or reset battle")

                if let message = session.workspace.saveError ?? session.workspace.lastError {
                    Text(message).font(.caption).foregroundStyle(.primary)
                }

                if let error = session.loadError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }

            Section("Match") {
                if let round = session.replayingRound {
                    let source = session.replayIsFromPreviousMatch ? " from a previous match" : ""
                    Text("Replaying round \(round)\(source). Reset loads the current editor buffers.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Rounds") {
                    TextField("20", text: roundsBinding)
                        .accessibilityLabel("Match rounds")
                        .textFieldStyle(.roundedBorder)
                        .font(.caption.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .labelsHidden()
                        .frame(maxWidth: 70)
                }
                HStack(spacing: 8) {
                    Button {
                        session.isMatchRunning ? session.cancelMatch() : session.runMatch()
                    } label: {
                        Label(session.isMatchRunning ? "Cancel" : "Run Match",
                              systemImage: session.isMatchRunning ? "xmark.circle" : "flag.checkered")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(session.slots.count < 2 && !session.isMatchRunning)
                    .help("Matches assemble with the selected ROUNDS count. Editor checks use one round.")
                    if session.isMatchRunning, let match = session.match {
                        ProgressView().controlSize(.small)
                        Text("\(match.results.count)/\(match.totalRounds)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                if session.slots.contains(where: { $0.pinnedAddress != nil }) {
                    Text("Matches use new placements. Pins apply only to single battles.")
                        .font(.caption)
                }
                if let match = session.match {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 4)], alignment: .leading) {
                        ForEach(Array(match.wins.enumerated()), id: \.offset) { index, wins in
                            HStack(spacing: 4) {
                                Text("W\(index + 1)").font(.caption.bold())
                                    .padding(3).background(Palette.warrior(index).opacity(0.30),
                                                           in: RoundedRectangle(cornerRadius: 4))
                                Text("\(wins)").font(.callout.monospacedDigit())
                            }
                            .accessibilityRepresentation {
                                Text(verbatim: "W\(index + 1), \(wins) \(wins == 1 ? "win" : "wins")")
                            }
                        }
                        Text("Ties \(match.ties)").font(.callout.monospacedDigit())
                    }
                    .help("Wins by warrior and total ties")
                    if !match.results.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 19), spacing: 3)], spacing: 3) {
                            ForEach(match.results) { result in
                                Button { session.replayRound(result) } label: {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(chipColor(result))
                                        .frame(height: 19)
                                        .overlay {
                                            let ids = result.outcome.survivors
                                            Text(ids.count == 1 ? "\(ids[0] + 1)" : "=")
                                                .font(.caption.bold()).foregroundStyle(.white)
                                                .frame(width: 15, height: 15)
                                                .background(.black.opacity(0.78), in: Circle())
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(chipHelp(result))
                                .help(chipHelp(result))
                            }
                        }
                        Text("Choose a round to replay it. Numbers show the winner. = means a tie.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Warriors") {
                // Real drag-and-drop (ForEach.onMove is inert outside a List):
                // rows are draggable; dropping on a row inserts before it.
                ForEach(session.slots) { slot in
                    warriorRow(slot)
                        .draggable("corewar-warrior-\(slot.id)")
                        .dropDestination(for: String.self) { items, _ in
                            guard let index = draggedIndex(items) else { return false }
                            session.moveWarrior(from: index, before: slot.id)
                            return true
                        } isTargeted: { targeted in
                            dropTarget = targeted ? slot.id : nil
                        }
                        .overlay(alignment: .top) {
                            if dropTarget == slot.id {
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(height: 2)
                            }
                        }
                }
                if let warning = session.separationWarning {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                Menu {
                    Button("New Warrior") {
                        session.addBlankWarrior()
                    }
                    Divider()
                    ForEach(Library.entries) { entry in
                        let fits = session.assembles(entry.source)
                        Button(fits ? entry.name : "\(entry.name) — doesn't fit this core") {
                            session.addWarrior(source: entry.source)
                        }
                        .disabled(!fits)
                    }
                    Divider()
                    Button("From the Library window…") {
                        openWindow(id: LibraryWindowID.id)
                    }
                } label: {
                    Label("Add warrior", systemImage: "plus")
                        .font(.callout)
                }
                .menuStyle(.borderlessButton)
                .disabled(!session.canAddWarrior)
                .help("Start a warrior from scratch (⌘N), add a classic, or open the Library for templates")
                .dropDestination(for: String.self) { items, _ in
                    // Dropping below the roster moves the warrior to the end.
                    guard let index = draggedIndex(items) else { return false }
                    session.moveWarrior(from: index, before: session.slots.count)
                    return true
                } isTargeted: { targeted in
                    dropTarget = targeted ? -1 : nil
                }
                .overlay(alignment: .top) {
                    if dropTarget == -1 {
                        Rectangle().fill(Color.accentColor).frame(height: 2)
                    }
                }

                Button {
                    openWindow(id: LibraryWindowID.id)
                } label: {
                    Label("Library & Scenarios…", systemImage: "books.vertical")
                        .font(.callout)
                }
                .help("Classic warriors, scenarios, templates, and the field guide (⌘⇧L)")
            }
        }
        .formStyle(.grouped)
    }

    /// Caption above, segments spanning the full sidebar width — segmented
    /// pickers with inline labels right-justify awkwardly in a grouped Form.
    private func labeledSegments(
        _ title: String, @ViewBuilder picker: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            picker()
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 2)
    }

    private var pspaceBinding: Binding<Bool> {
        Binding(
            get: { session.config.pspaceEnabled },
            set: { enabled in
                session.config.pspaceEnabled = enabled
                session.loadBattle()
            })
    }

    private var roundsBinding: Binding<String> {
        Binding(
            get: { String(session.matchRounds) },
            set: { if let rounds = Int($0), rounds > 0 { session.matchRounds = min(rounds, 1_000) } })
    }

    private func chipColor(_ result: MatchRoundResult) -> Color {
        if result.outcome.survivors.count == 1 {
            return Palette.warrior(result.outcome.survivors[0])
        }
        return Color.gray.opacity(0.45)
    }

    private func chipHelp(_ result: MatchRoundResult) -> String {
        let outcome: String
        if result.outcome.survivors.count == 1,
           result.warriors.indices.contains(result.outcome.survivors[0]) {
            outcome = "\(result.warriors[result.outcome.survivors[0]].displayName) wins"
        } else {
            outcome = "tie"
        }
        return "Replay round \(result.id + 1). \(outcome) at cycle \(result.endCycle)."
    }

    private var pauseCycleBinding: Binding<String> {
        Binding(
            get: { session.pauseAtCycle.map(String.init) ?? "" },
            set: { session.pauseAtCycle = Int($0) })
    }

    private var seedBinding: Binding<String> {
        Binding(
            get: { String(session.seed) },
            set: { newValue in
                if let seed = UInt64(newValue) { session.seed = seed }
            })
    }

    private var placementBinding: Binding<PlacementMode> {
        Binding(
            get: { session.placementMode },
            set: { mode in
                session.placementMode = mode
                session.loadBattle()
            })
    }

    private var presetBinding: Binding<Preset> {
        Binding(
            get: {
                Preset.allCases.first {
                    BattleSession.sameBattleParameters($0.config, session.config)
                } ?? .standard
            },
            set: { preset in
                session.applyPreset(preset.config)
            })
    }

    /// Roster rows are the master list (ui-spec v0.3): clicking selects the
    /// warrior everywhere — editor buffer, inspector focus. Pin-address
    /// editing lives in the Warrior inspector now, keeping rows slim.
    @ViewBuilder
    private func warriorRow(_ slot: BattleSession.Slot) -> some View {
        let engine = session.engine
        let processCount = engine.map { $0.queues[slot.id].count } ?? 0
        let alive = engine.map { $0.alive[slot.id] } ?? false
        let selected = session.selectedWarrior == slot.id
        let state = engine == nil ? "Not loaded" : alive ? (processCount == 1 ? "1 live process" : "\(processCount) live processes") : "Eliminated"
        let start = slot.loadAddress.map { "Starts at \($0). " } ?? ""
        let summary = (slot.hasUnsavedChanges ? "Unsaved. " : "") + start + state
        HStack(spacing: 8) {
            Button {
                session.selectedWarrior = slot.id
                session.locateWarrior(slot.id)
            } label: {
                warriorLabel(slot, selected: selected, alive: alive, processCount: processCount)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("W\(slot.id + 1) \(slot.displayName)")
            .accessibilityValue(summary)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityActions {
                if slot.id > 0 {
                    Button("Move earlier") { session.moveWarrior(from: slot.id, before: slot.id - 1) }
                }
                if slot.id + 1 < session.slots.count {
                    Button("Move later") { session.moveWarrior(from: slot.id, before: slot.id + 2) }
                }
            }
            .help("Select and locate this warrior (⌘\(slot.id + 1))")
            Button {
                session.removeWarrior(at: slot.id)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .disabled(!session.canRemoveWarrior)
            .accessibilityLabel("Remove W\(slot.id + 1) \(slot.displayName)")
            .help("Remove this warrior")
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            selected ? Color.accentColor.opacity(0.16) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6))
    }

    private func warriorLabel(_ slot: BattleSession.Slot, selected: Bool,
                              alive: Bool, processCount: Int) -> some View {
        HStack(spacing: 5) {
            Text("W\(slot.id + 1)").font(.caption.bold())
                .padding(3).background(Palette.warrior(slot.id).opacity(0.30), in: RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(slot.displayName)
                        .font(.callout.weight(selected ? .semibold : .medium))
                    if slot.hasUnsavedChanges || slot.isEdited {
                        Text(slot.hasUnsavedChanges ? "unsaved" : "edited")
                            .font(.caption2)
                            .foregroundStyle(.primary)
                    }
                    if let dialect = slot.declaredDialect, let label = dialect.badgeLabel {
                        Text(label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .help(dialect.badgeHelp ?? "")
                    }
                }
                if let address = slot.loadAddress {
                    Text("@ \(address)\(session.replayingRound == nil && slot.pinnedAddress == address ? " (pinned)" : "")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 1)
            if session.engine != nil {
                Text("\(processCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("Live processes")
                Image(systemName: alive ? "heart.fill" : "xmark.circle")
                    .foregroundStyle(alive ? .green : .secondary)
                    .help(alive ? "Alive" : "Eliminated")
            }
        }
        .contentShape(Rectangle())
    }
}
