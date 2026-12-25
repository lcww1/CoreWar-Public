import CoreWarKit
import SwiftUI

extension BattleSession {
    /// When nothing is pinned, centre inspection on the next instruction.
    var inspectionAddress: Int? {
        guard let engine else { return nil }
        if let pinnedCell, engine.core.indices.contains(pinnedCell) { return pinnedCell }
        if let next = engine.nextWarrior, let pc = engine.queues[next].front { return pc }
        return lastRecord?.pc ?? 0
    }

    var nearbyAddresses: [Int] {
        guard let engine, let center = inspectionAddress else { return [] }
        let count = min(5, engine.core.count)
        return (0..<count).map { engine.config.norm(center + $0 - count / 2) }
    }

    func requestCellAddress() {
        guard let address = inspectionAddress else { return }
        inspectCell(address)
        addressFocusRequested = true
    }

    func inspectCell(_ address: Int) {
        guard let engine, engine.core.indices.contains(address) else { return }
        pause()
        battleFocusMode = false
        inspectorTab = .cell
        revealCell(address)
    }

    func moveInspection(by offset: Int) {
        guard let engine, let address = inspectionAddress else { return }
        inspectCell(engine.config.norm(address + offset))
    }

    func moveAndAnnounceCell(by offset: Int) {
        moveInspection(by: offset)
        if let address = pinnedCell {
            announceFeedback(cellSummary(address))
        }
    }

    func cellOwnerLabel(_ address: Int) -> String {
        switch provenance(of: address) {
        case .poke: return "Edited"
        case .write(let id, _, _): return "W\(id + 1)"
        case nil:
            if let id = originalCodeOwner(of: address) { return "W\(id + 1)" }
            return "Untouched"
        }
    }

    func cellSummary(_ address: Int) -> String {
        guard let engine, engine.core.indices.contains(address) else { return "No cell" }
        let owner = cellOwnerLabel(address)
        var parts = ["Cell \(address)", engine.core[address].spokenDescription,
                     owner.hasPrefix("W") ? "Owner \(owner)" : owner]
        for id in engine.aliveWarriors where engine.queues[id].front == address {
            parts.append("W\(id + 1) \(slots[id].displayName) queued here")
        }
        if watchedCells.contains(address) {
            parts.append(isWatchPausing(address) ? "Pauses on write" : "Monitored")
        }
        return parts.joined(separator: ", ")
    }

    var coreSummary: String {
        guard let engine else { return "No battle loaded" }
        // VoiceOver re-reads the value after a keyboard move. Lead with the
        // instruction the learner asked for, before any unchanged context.
        var parts = [pinnedCell.map(cellSummary) ?? "\(engine.core.count) cells",
                     "Cycle \(engine.cycle)"]
        if let next = engine.nextWarrior, let address = engine.queues[next].front {
            parts.append("Next W\(next + 1) \(slots[next].displayName) at \(address)")
        }
        return parts.joined(separator: ". ")
    }
}

struct CellNavigator: View {
    let session: BattleSession
    @State private var input = ""
    @FocusState private var focused: Bool
    @State private var invalid = false

    var body: some View {
        if let engine = session.engine {
            HStack {
                Button { session.moveAndAnnounceCell(by: -1) } label: {
                    Label("Previous cell", systemImage: "chevron.left")
                }
                .labelStyle(.iconOnly)
                .help("Previous cell (⌘[)")
                TextField("Cell address", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .focused($focused)
                    .onChange(of: input) { invalid = false }
                    .onSubmit(go)
                    .onExitCommand { session.playbackFocusRequest = .core }
                    .accessibilityLabel("Cell address")
                    .accessibilityHint("Enter 0 through \(engine.core.count - 1) and press Return.")
                Button("Go", action: go)
                    .accessibilityLabel("Go to cell")
                Button { session.moveAndAnnounceCell(by: 1) } label: {
                    Label("Next cell", systemImage: "chevron.right")
                }
                .labelStyle(.iconOnly)
                .help("Next cell (⌘])")
            }
            .onChange(of: session.pinnedCell, initial: true) {
                input = session.pinnedCell.map(String.init) ?? ""
                invalid = false
            }
            .onChange(of: session.addressFocusRequested, initial: true) {
                if session.addressFocusRequested {
                    input = ""
                    session.addressFocusRequested = false
                    focused = true
                }
            }
            if invalid {
                Label("Use an address from 0 to \(engine.core.count - 1).",
                      systemImage: "exclamationmark.triangle")
            }
        }
    }

    private func go() {
        guard let engine = session.engine else { return }
        guard let address = Int(input.trimmingCharacters(in: .whitespaces)),
              engine.core.indices.contains(address) else {
            invalid = true
            announceFeedback("Use an address from 0 to \(engine.core.count - 1).")
            return
        }
        invalid = false
        input = String(address)
        session.inspectCell(address)
        announceFeedback(session.cellSummary(address))
    }
}

/// A bounded text alternative to the canvas, shared by free play and the lesson.
struct NearbyCells: View {
    let session: BattleSession
    var isLesson = false

    var body: some View {
        if let engine = session.engine {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(session.nearbyAddresses, id: \.self) { address in
                    let selected = address == session.inspectionAddress
                    let row = HStack(spacing: 6) {
                        Image(systemName: "arrow.right").opacity(selected ? 1 : 0)
                        Text(String(address)).fontWeight(.semibold)
                        Text(engine.core[address].description)
                        Spacer(minLength: 0)
                        Text(session.cellOwnerLabel(address)).font(.caption)
                        if isLesson { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                    }
                    .font(.system(.callout, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(selected ? Color.accentColor.opacity(0.18) : .clear,
                                in: RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())

                    if isLesson {
                        LessonCellButton(session: session, address: address, row: row)
                    } else {
                        Button { session.inspectCell(address) } label: { row }
                            .buttonStyle(.plain)
                            .accessibilityLabel(session.cellSummary(address))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }
}
