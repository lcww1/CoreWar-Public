/// Event schema per engine-spec.md §8. Every mutating event carries its prior
/// value; a StepRecord is the atomic undo unit (see `Engine.unstep`).

public typealias WarriorID = Int

public enum OperandSide: UInt8, Hashable, Sendable {
    case a, b
}

public enum WriteCause: UInt8, Hashable, Sendable {
    case moveDest, arith, decrement, increment
}

public enum QueueReason: UInt8, Hashable, Sendable {
    case continuation, jump, skip, split
}

public enum DeathCause: UInt8, Hashable, Sendable {
    case executedDAT, divideByZero
}

public enum EndReason: UInt8, Hashable, Sendable {
    case lastStanding, cycleLimit
    // stateRepeat: reserved for the optional early-tie optimization (spec §4).
}

public enum Event: Hashable, Sendable {
    /// Operand resolution trace for one side; powers the UI decode line.
    /// `indirectionCell` is the intermediate cell for indirect modes, nil otherwise.
    /// `snapshot` is the buffered instruction copy (IRA/IRB) taken at resolution time.
    case operandResolved(
        side: OperandSide, mode: AddressMode, rawValue: Int,
        indirectionCell: Int?, finalAddress: Int, snapshot: Instruction
    )
    case coreRead(address: Int)
    case coreWrite(address: Int, before: Instruction, after: Instruction, cause: WriteCause)
    case taskQueued(warrior: WarriorID, address: Int, reason: QueueReason)
    /// An enqueue hit the maxProcesses cap and was silently dropped (spec §3.3).
    case taskDropped(warrior: WarriorID, address: Int)
    case processDied(warrior: WarriorID, pc: Int, cause: DeathCause)
    case warriorEliminated(warrior: WarriorID, cycle: Int)
    case pspaceRead(warrior: WarriorID, index: Int)
    case pspaceWrite(warrior: WarriorID, index: Int, before: Int, after: Int)
    case roundEnded(reason: EndReason, survivors: [WarriorID], cycle: Int)
}

/// One executed instruction: the atomic unit of simulation, recording, and undo.
public struct StepRecord: Hashable, Sendable {
    /// Scheduling-pass number at execution time (engine-spec §4).
    public let cycle: Int
    public let warrior: WarriorID
    /// Absolute address of the executed cell.
    public let pc: Int
    /// The instruction register (IR): the cell as fetched, before any side effects.
    public let instruction: Instruction
    /// Events in occurrence order; mutation order matches for invertibility.
    public let events: [Event]
}

public struct RoundOutcome: Hashable, Sendable {
    public let reason: EndReason
    /// Alive warriors at round end. One = winner; several = tie; empty = solo death.
    public let survivors: [WarriorID]
    public let cycle: Int
}
