/// Render state per ui-spec §3.2, folded from the engine's event stream.
/// Pure timestamps: decay is computed from event age at draw time, so nothing
/// mutates per frame — the Canvas just asks "how old is this cell's last event".

import Foundation
import Observation
import CoreWarKit

@MainActor
public final class RenderModel {
    // Observe one timestamp per batch, not the per-cell arrays in the hot path.
    @MainActor @Observable final class Activity { var lastChange = 0.0 }
    let activity = Activity()
    public private(set) var coreSize = 0
    static let userEdit: Int16 = -2
    /// Last writer per cell. Negative values distinguish untouched and edited cells.
    public private(set) var owner: [Int16] = []
    public private(set) var lastWrite: [Double] = []
    public private(set) var readOwner: [Int16] = []
    public private(set) var lastRead: [Double] = []
    public private(set) var lastExec: [Double] = []
    public private(set) var execOwner: [Int16] = []
    public private(set) var lastDeath: [Double] = []
    /// Bumped on reset so views can re-derive geometry.
    public private(set) var generation = 0

    private static let distantPast = -1.0e12

    public init() {}

    public func reset(config: BattleConfig, warriors: [LoadedWarrior], at now: Double) {
        activity.lastChange = now
        pulses.removeAll()
        coreSize = config.coreSize
        owner = Array(repeating: -1, count: coreSize)
        lastWrite = Array(repeating: Self.distantPast, count: coreSize)
        readOwner = Array(repeating: -1, count: coreSize)
        lastRead = Array(repeating: Self.distantPast, count: coreSize)
        lastExec = Array(repeating: Self.distantPast, count: coreSize)
        execOwner = Array(repeating: -1, count: coreSize)
        lastDeath = Array(repeating: Self.distantPast, count: coreSize)
        // Loaded code starts as mostly-settled owner tint (ui-spec §3.2).
        for warrior in warriors {
            pulse(addresses: [config.norm(warrior.loadAddress + warrior.orgOffset)], warrior: warrior.id, at: now)
            for offset in warrior.code.indices {
                let address = (warrior.loadAddress + offset) % coreSize
                owner[address] = Int16(warrior.id)
                lastWrite[address] = now - 0.75
            }
        }
        generation += 1
    }

    /// Time-travel rebuild (ui-spec §4.3): show the core as of a viewed
    /// moment — settled owner tints, no stale flashes, a single exec marker
    /// at the viewed instruction.
    public func rebuildForScrub(
        owners: [Int16], execPC: Int?, execWarrior: WarriorID?, at now: Double
    ) {
        guard coreSize > 0, owners.count == coreSize else { return }
        activity.lastChange = now
        pulses.removeAll()
        owner = owners
        lastWrite = owner.map { $0 >= 0 ? now - 0.75 : Self.distantPast }
        lastRead = Array(repeating: Self.distantPast, count: coreSize)
        readOwner = Array(repeating: -1, count: coreSize)
        lastExec = Array(repeating: Self.distantPast, count: coreSize)
        execOwner = Array(repeating: -1, count: coreSize)
        lastDeath = Array(repeating: Self.distantPast, count: coreSize)
        if let execPC, let execWarrior {
            lastExec[execPC] = now
            execOwner[execPC] = Int16(execWarrior)
        }
    }

    /// Locate pulses: expanding rings marking a warrior's process positions
    /// ("where IS Mice?") — the answer when last-writer coloring can't show
    /// an alive warrior (e.g. a tandem imp whose trail is relaundered every
    /// cycle by the one behind it).
    public struct LocatePulse: Sendable {
        public let address: Int
        public let warrior: Int
        public let at: Double
    }
    public private(set) var pulses: [LocatePulse] = []

    public func pulse(addresses: [Int], warrior: Int, at now: Double) {
        activity.lastChange = now
        pulses.removeAll { now - $0.at > 2 }
        pulses.append(contentsOf: addresses.map {
            LocatePulse(address: $0, warrior: warrior, at: now)
        })
    }

    /// Blank the view entirely (failed loads): the grid shows its
    /// "load a battle" placeholder rather than an empty black void.
    public func clear() {
        activity.lastChange = 0
        pulses.removeAll()
        coreSize = 0
        owner = []
        lastWrite = []
        readOwner = []
        lastRead = []
        lastExec = []
        execOwner = []
        lastDeath = []
        generation += 1
    }

    func markUserEdit(at address: Int) {
        guard owner.indices.contains(address) else { return }
        owner[address] = Self.userEdit
        lastWrite[address] = Self.distantPast
    }

    public func apply(_ records: [StepRecord], at now: Double) {
        guard coreSize > 0 else { return }
        activity.lastChange = now
        for record in records {
            lastExec[record.pc] = now
            execOwner[record.pc] = Int16(record.warrior)
            for event in record.events {
                switch event {
                case .coreWrite(let address, _, _, _):
                    owner[address] = Int16(record.warrior)
                    lastWrite[address] = now
                case .coreRead(let address):
                    readOwner[address] = Int16(record.warrior)
                    lastRead[address] = now
                case .processDied(_, let pc, _):
                    lastDeath[pc] = now
                default:
                    break
                }
            }
        }
    }
}
