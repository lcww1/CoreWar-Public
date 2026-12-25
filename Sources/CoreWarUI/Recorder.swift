/// Recording layer per ui-spec §4.3 and engine-spec §8 consumers: full
/// StepRecord history, periodic engine snapshots for random seek, a
/// per-address write index (binary-searchable provenance), and first-class
/// poke entries so history stays scrubbable across sandbox edits.
///
/// Positions are "steps executed since load": position p means records[0..<p]
/// have been executed. Snapshots store the engine state *at* a position
/// (pokes made at that position already applied). Every poke takes a snapshot
/// at its step, which guarantees "latest snapshot ≤ target, replay forward"
/// reconstructs correctly with no special poke handling on that path.

import Foundation
import CoreWarKit

@MainActor
public final class Recorder {

    public struct PokeEntry: Equatable, Sendable {
        public let cycle: Int
        public let step: Int
        public let address: Int
        public let before: Instruction
        public let after: Instruction
    }

    public struct Elimination: Equatable, Sendable {
        public let step: Int      // position *after* the fatal record executed
        public let warrior: WarriorID
        public let cycle: Int
    }

    /// Playback stops at the recording limit. Never allow the engine to
    /// advance beyond the last reversible step.
    public static let recordCap = 1_500_000
    static let snapshotStride = 10_000

    public private(set) var records: [StepRecord] = []
    public private(set) var snapshots: [(step: Int, engine: Engine)] = []
    /// Per-address record indices of coreWrites, ascending.
    public private(set) var writeSteps: [[Int32]] = []
    public private(set) var eliminations: [Elimination] = []
    /// Record indices of process deaths (any warrior), ascending — the
    /// stalemate hint's "nothing has died lately" signal.
    public private(set) var processDeathSteps: [Int] = []
    public private(set) var pokes: [PokeEntry] = []
    /// (cycle, per-warrior process counts) sampled as the run advances.
    public private(set) var procSeries: [(cycle: Int, counts: [Int])] = []
    public var atCapacity: Bool { records.count >= limit }
    private let limit: Int

    private var procSampleStride = 1
    private var coreSize = 0

    public init(limit: Int = Recorder.recordCap) {
        self.limit = min(Self.recordCap, max(1, limit))
    }

    public func clear() {
        records.removeAll()
        snapshots.removeAll()
        writeSteps.removeAll()
        eliminations.removeAll()
        processDeathSteps.removeAll()
        pokes.removeAll()
        procSeries.removeAll()
        coreSize = 0
    }

    public func reset(initial engine: Engine) {
        records.removeAll(keepingCapacity: true)
        snapshots = [(0, engine)]
        coreSize = engine.config.coreSize
        writeSteps = Array(repeating: [], count: coreSize)
        eliminations.removeAll()
        processDeathSteps.removeAll()
        pokes.removeAll()
        procSeries = [(0, engine.queues.map(\.count))]
        procSampleStride = max(1, engine.config.maxCycles / 1_000)
    }

    public var tip: Int { records.count }

    /// Append a freshly executed record; call with the engine state *after*
    /// the step so snapshots and samples can be taken on stride boundaries.
    public func append(_ record: StepRecord, engineAfter: Engine) {
        guard !atCapacity else { return }
        let index = Int32(records.count)
        records.append(record)
        for event in record.events {
            switch event {
            case .coreWrite(let address, _, _, _):
                writeSteps[address].append(index)
            case .warriorEliminated(let warrior, let cycle):
                eliminations.append(
                    Elimination(step: records.count, warrior: warrior, cycle: cycle))
            case .processDied:
                processDeathSteps.append(Int(index))
            default:
                break
            }
        }
        if records.count % Self.snapshotStride == 0 {
            snapshots.append((records.count, engineAfter))
        }
        if let last = procSeries.last, engineAfter.cycle >= last.cycle + procSampleStride {
            procSeries.append((engineAfter.cycle, engineAfter.queues.map(\.count)))
        }
    }

    /// Record a poke made at `step` and snapshot the poked engine there,
    /// making the branch point a reconstruction anchor.
    public func recordPoke(
        step: Int, address: Int, before: Instruction, after: Instruction,
        engineAfter: Engine
    ) {
        pokes.append(PokeEntry(cycle: engineAfter.cycle, step: step, address: address, before: before, after: after))
        snapshots.append((step, engineAfter))
    }

    /// Discard everything after `step` (poke branching: the forward segment
    /// is superseded). Pokes *at* `step` are kept.
    public func truncate(to step: Int) {
        guard step < records.count else { return }
        let cutCycle = records[step].cycle
        records.removeSubrange(step...)
        for address in writeSteps.indices {
            while let last = writeSteps[address].last, last >= Int32(step) {
                writeSteps[address].removeLast()
            }
        }
        snapshots.removeAll { $0.step > step }
        eliminations.removeAll { $0.step > step }
        processDeathSteps.removeAll { $0 >= step }  // record indices ≥ step are gone
        pokes.removeAll { $0.step > step }
        procSeries.removeAll { $0.cycle > cutCycle }
    }

    public func latestSnapshot(atOrBefore step: Int) -> (step: Int, engine: Engine) {
        // Snapshots are appended in nondecreasing step order; later entries at
        // the same step (poke snapshots) supersede earlier ones.
        var best = snapshots[0]
        for snapshot in snapshots where snapshot.step <= step {
            if snapshot.step >= best.step { best = snapshot }
        }
        return best
    }

    /// Record index of the last coreWrite to `address` strictly before record
    /// index `step`, or nil if the cell was never written in that range.
    public func lastWrite(at address: Int, before step: Int) -> Int? {
        guard writeSteps.indices.contains(address) else { return nil }
        let steps = writeSteps[address]
        var low = 0
        var high = steps.count - 1
        var result: Int? = nil
        while low <= high {
            let mid = (low + high) / 2
            if steps[mid] < Int32(step) {
                result = Int(steps[mid])
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }

    /// Cycle of the most recent process death on record; nil = none yet.
    public var lastProcessDeathCycle: Int? {
        processDeathSteps.last.map { records[$0].cycle }
    }

    public func pokes(at step: Int) -> [PokeEntry] {
        pokes.filter { $0.step == step }
    }

    /// The most recent poke to `address` applied at or before position `step`.
    /// The pokes array stays chronological (appends after truncation), so the
    /// last match is the latest; pokes are few, a linear scan is fine.
    public func lastPoke(at address: Int, atOrBefore step: Int) -> PokeEntry? {
        pokes.last { $0.address == address && $0.step <= step }
    }

    /// Owner (last writer) of every cell as of `position`, for scrub-time
    /// render rebuilds. -1 = never written, -2 = last edited by the user.
    public func owners(at position: Int, coreSize: Int) -> [Int16] {
        var owners = Array(repeating: Int16(-1), count: coreSize)
        for address in 0..<coreSize {
            if let index = lastWrite(at: address, before: position) {
                owners[address] = Int16(records[index].warrior)
            }
        }
        for edit in pokes where edit.step <= position && owners.indices.contains(edit.address) {
            if edit.step > (lastWrite(at: edit.address, before: position) ?? -1) {
                owners[edit.address] = RenderModel.userEdit
            }
        }
        return owners
    }
}
