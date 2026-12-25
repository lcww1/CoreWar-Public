/// The MARS engine per engine-spec.md §4–§5 and §9.
///
/// A pure value-semantics state machine: copying an Engine IS taking a snapshot
/// (spec §9). Deterministic — no RNG, no clocks. Placement is decided by the
/// Loader before init. Emits one StepRecord per executed instruction whose
/// events, applied in order, describe every mutation (and carry prior values,
/// so `unstep` can invert them exactly).

public struct Engine: Equatable, Sendable {
    public let config: BattleConfig
    public let warriors: [LoadedWarrior]

    public private(set) var core: [Instruction]
    public private(set) var queues: [ProcessQueue]
    /// P-space is always allocated (the pspaceEnabled gate lives in the assembler,
    /// spec §3.4/§3.5), so engine semantics never fork on the toggle.
    public private(set) var pspaces: [[Int]]
    public private(set) var cycle: Int = 0
    public private(set) var alive: [Bool]
    public private(set) var aliveCount: Int
    public private(set) var outcome: RoundOutcome?
    /// Index of the warrior that executes next.
    private var turnSlot: Int = 0

    // A fixed boundary, even if the first warrior dies mid-round. Crossing
    // it completes a full pass, and unstep needs no extra mutable state.
    private let cycleStartSlot: Int

    /// Rotate both the first mover and the boundary for counting full cycles.
    public init(
        config: BattleConfig, warriors: [LoadedWarrior],
        pspaces initialPspaces: [[Int]]? = nil, startingSlot: Int = 0
    ) {
        precondition(!warriors.isEmpty, "at least one warrior required")
        self.config = config
        self.warriors = warriors
        core = Array(repeating: .background, count: config.coreSize)
        for w in warriors {
            let base = config.norm(w.loadAddress)
            for (i, inst) in w.code.enumerated() {
                core[config.norm(base + i)] = Self.normalized(inst, for: config)
            }
        }
        queues = warriors.map { w in
            var q = ProcessQueue(capacity: config.maxProcesses)
            let base = config.norm(w.loadAddress)
            let start = config.norm(w.orgOffset)
            _ = q.pushBack(config.norm(base + start))
            return q
        }
        if let initialPspaces {
            precondition(initialPspaces.count == warriors.count)
            pspaces = initialPspaces.map { p in
                var p = p
                if p.count < config.pspaceSize {
                    p.append(contentsOf: Array(repeating: 0, count: config.pspaceSize - p.count))
                } else if p.count > config.pspaceSize {
                    p.removeLast(p.count - config.pspaceSize)
                }
                for i in p.indices where !(0..<config.coreSize).contains(p[i]) {
                    p[i] = config.norm(p[i])
                }
                return p
            }
        } else {
            // Round-1 P-space: zeros except cell 0 = CORESIZE-1 ("no previous
            // result", pMARS's deliberate unlikely number — V11a confirmed
            // against pmars.c:407). Coordinators write results between rounds.
            pspaces = warriors.map { _ in
                var pspace = Array(repeating: 0, count: config.pspaceSize)
                pspace[0] = config.coreSize - 1
                return pspace
            }
        }
        alive = Array(repeating: true, count: warriors.count)
        aliveCount = warriors.count
        cycleStartSlot = ((startingSlot % warriors.count) + warriors.count) % warriors.count
        turnSlot = cycleStartSlot
    }

    public var aliveWarriors: [WarriorID] {
        alive.indices.filter { alive[$0] }
    }

    /// The warrior that will execute the next step (nil once ended).
    public var nextWarrior: WarriorID? {
        outcome == nil ? turnSlot : nil
    }

    // MARK: - Stepping

    /// Execute one instruction. Returns nil once the round has ended.
    public mutating func step() -> StepRecord? {
        guard outcome == nil else { return nil }
        let w = turnSlot
        var events: [Event] = []
        events.reserveCapacity(8)

        guard let pc = queues[w].popFront() else {
            preconditionFailure("scheduled warrior \(w) has empty queue")
        }
        let ir = core[pc]
        let recordCycle = cycle

        // Operand evaluation: A fully (side effects committed), then B (spec §5.1).
        let a = evaluateOperand(side: .a, mode: ir.aMode, raw: ir.aValue, pc: pc, events: &events)
        let b = evaluateOperand(side: .b, mode: ir.bMode, raw: ir.bValue, pc: pc, events: &events)

        let dst = config.norm(pc + b.pointer)
        let jumpTarget = config.norm(pc + a.pointer)
        let next = config.norm(pc + 1)
        let skip = config.norm(pc + 2)

        var deathCause: DeathCause? = nil
        var toQueue: [(address: Int, reason: QueueReason)] = []

        switch ir.opcode {
        case .dat:
            deathCause = .executedDAT

        case .mov:
            let before = core[dst]
            var after = before
            if ir.modifier == .i {
                after = a.snapshot
            } else {
                for pair in ir.modifier.pairs {
                    after.setField(pair.dst, a.snapshot.field(pair.src))
                }
            }
            core[dst] = after
            events.append(.coreWrite(address: dst, before: before, after: after, cause: .moveDest))
            toQueue = [(next, .continuation)]

        case .add, .sub, .mul:
            let before = core[dst]
            var after = before
            for pair in ir.modifier.pairs {
                let lhs = b.snapshot.field(pair.dst)
                let rhs = a.snapshot.field(pair.src)
                let value: Int
                switch ir.opcode {
                case .add: value = lhs + rhs
                case .sub: value = lhs - rhs
                default: value = lhs * rhs
                }
                after.setField(pair.dst, config.norm(value))
            }
            core[dst] = after
            events.append(.coreWrite(address: dst, before: before, after: after, cause: .arith))
            toQueue = [(next, .continuation)]

        case .div, .mod:
            // Per spec §5.3: zero divisor kills the process; with .F/.X the pair
            // whose divisor is non-zero still writes (⚠︎VERIFY V4).
            let before = core[dst]
            var after = before
            var wrote = false
            var killed = false
            for pair in ir.modifier.pairs {
                let divisor = a.snapshot.field(pair.src)
                if divisor == 0 {
                    killed = true
                } else {
                    let lhs = b.snapshot.field(pair.dst)
                    after.setField(pair.dst, ir.opcode == .div ? lhs / divisor : lhs % divisor)
                    wrote = true
                }
            }
            if wrote {
                core[dst] = after
                events.append(.coreWrite(address: dst, before: before, after: after, cause: .arith))
            }
            if killed {
                deathCause = .divideByZero
            } else {
                toQueue = [(next, .continuation)]
            }

        case .jmp:
            toQueue = [(jumpTarget, .jump)]

        case .jmz:
            let allZero = ir.modifier.oneSidedFields.allSatisfy { b.snapshot.field($0) == 0 }
            toQueue = [allZero ? (jumpTarget, .jump) : (next, .continuation)]

        case .jmn:
            // Jump iff tested value(s) not all zero (⚠︎VERIFY V5).
            let allZero = ir.modifier.oneSidedFields.allSatisfy { b.snapshot.field($0) == 0 }
            toQueue = [!allZero ? (jumpTarget, .jump) : (next, .continuation)]

        case .djn, .djz:
            // ICWS '94 §5.5.11 decrements the live target and the buffered
            // B-value separately. A postincrement may have changed the target.
            let before = core[dst]
            var after = before
            for field in ir.modifier.oneSidedFields {
                after.setField(field, config.norm(after.field(field) - 1))
            }
            core[dst] = after
            events.append(.coreWrite(address: dst, before: before, after: after, cause: .decrement))
            let allZero = ir.modifier.oneSidedFields.allSatisfy {
                config.norm(b.snapshot.field($0) - 1) == 0
            }
            // The historical DJZ extension takes the opposite branch.
            let jump = ir.opcode == .djn ? !allZero : allZero
            toQueue = [jump ? (jumpTarget, .jump) : (next, .continuation)]

        case .jmg:
            // Dewdney 1984 "jump if greater than zero". Values are stored
            // unsigned mod CORESIZE (negatives as complements), so ">0" is
            // read as non-zero — JMN semantics. ⚠︎UNVERIFIABLE — no pMARS
            // referent (spec §6).
            let allZero = ir.modifier.oneSidedFields.allSatisfy { b.snapshot.field($0) == 0 }
            toQueue = [!allZero ? (jumpTarget, .jump) : (next, .continuation)]

        case .seq, .sne:
            let equal: Bool
            if ir.modifier == .i {
                equal = a.snapshot == b.snapshot
            } else {
                equal = ir.modifier.pairs.allSatisfy {
                    a.snapshot.field($0.src) == b.snapshot.field($0.dst)
                }
            }
            let doSkip = ir.opcode == .seq ? equal : !equal
            toQueue = [doSkip ? (skip, .skip) : (next, .continuation)]

        case .slt:
            // Unsigned comparison over [0, M) — spec §2.
            let less = ir.modifier.pairs.allSatisfy {
                a.snapshot.field($0.src) < b.snapshot.field($0.dst)
            }
            toQueue = [less ? (skip, .skip) : (next, .continuation)]

        case .spl:
            // PC+1 queued first, then the split target (spec §5.3; ⚠︎VERIFY V3).
            toQueue = [(next, .continuation), (jumpTarget, .split)]

        case .nop:
            toQueue = [(next, .continuation)]

        case .ldp:
            // Single-pair op; .F/.X/.I execute as .B (V8 confirmed: pMARS
            // sim.c groups mF/mX/mI/mB into one case for LDP and STP).
            let pair = Self.pspacePair(ir.modifier)
            let index = a.snapshot.field(pair.src) % config.pspaceSize
            events.append(.pspaceRead(warrior: w, index: index))
            let before = core[dst]
            var after = before
            after.setField(pair.dst, pspaces[w][index])
            core[dst] = after
            events.append(.coreWrite(address: dst, before: before, after: after, cause: .moveDest))
            toQueue = [(next, .continuation)]

        case .stp:
            let pair = Self.pspacePair(ir.modifier)
            let value = a.snapshot.field(pair.src)
            let index = b.snapshot.field(pair.dst) % config.pspaceSize
            let beforeValue = pspaces[w][index]
            pspaces[w][index] = value
            events.append(.pspaceWrite(warrior: w, index: index, before: beforeValue, after: value))
            toQueue = [(next, .continuation)]
        }

        // Enqueue continuations (append order matters for unstep).
        for entry in toQueue {
            if queues[w].pushBack(entry.address) {
                events.append(.taskQueued(warrior: w, address: entry.address, reason: entry.reason))
            } else {
                events.append(.taskDropped(warrior: w, address: entry.address))
            }
        }

        if let cause = deathCause {
            events.append(.processDied(warrior: w, pc: pc, cause: cause))
        }

        // Elimination (only the executing warrior's queue can empty).
        if queues[w].isEmpty {
            alive[w] = false
            aliveCount -= 1
            events.append(.warriorEliminated(warrior: w, cycle: cycle))
            if aliveCount <= 1 {
                let survivors = aliveWarriors
                let ended = RoundOutcome(reason: .lastStanding, survivors: survivors, cycle: cycle)
                outcome = ended
                events.append(.roundEnded(reason: .lastStanding, survivors: survivors, cycle: cycle))
            }
        }

        // Count the boundary even when it falls inside a run of dead slots.
        if outcome == nil {
            var slot = turnSlot
            repeat {
                slot = slot + 1 == alive.count ? 0 : slot + 1
                if slot == cycleStartSlot { cycle += 1 }
            } while !alive[slot]
            if cycle >= config.maxCycles {
                let survivors = aliveWarriors
                outcome = RoundOutcome(reason: .cycleLimit, survivors: survivors, cycle: cycle)
                events.append(.roundEnded(reason: .cycleLimit, survivors: survivors, cycle: cycle))
            } else {
                turnSlot = slot
            }
        }

        return StepRecord(cycle: recordCycle, warrior: w, pc: pc, instruction: ir, events: events)
    }

    /// Run until the round ends or `maxSteps` instructions execute.
    public mutating func run(maxSteps: Int = Int.max) -> [StepRecord] {
        var records: [StepRecord] = []
        while records.count < maxSteps, let record = step() {
            records.append(record)
        }
        return records
    }

    // MARK: - Unstep

    /// Exactly invert the most recent step. The caller must pass the StepRecord
    /// that `step()` just returned (records must be unstepped in LIFO order).
    public mutating func unstep(_ record: StepRecord) {
        for event in record.events.reversed() {
            switch event {
            case .coreWrite(let address, let before, _, _):
                core[address] = before
            case .pspaceWrite(let warrior, let index, let before, _):
                pspaces[warrior][index] = before
            case .taskQueued(let warrior, let address, _):
                let popped = queues[warrior].popBack()
                assert(popped == address, "unstep queue mismatch")
            case .warriorEliminated(let warrior, _):
                alive[warrior] = true
                aliveCount += 1
            case .roundEnded:
                outcome = nil
            case .operandResolved, .coreRead, .taskDropped, .processDied, .pspaceRead:
                break
            }
        }
        queues[record.warrior].pushFront(record.pc)
        turnSlot = record.warrior
        cycle = record.cycle
    }

    /// LDP/STP field selection (V8, pMARS-confirmed): .AB/.BA/.A behave per
    /// the pair table; .B, .F, .X, and .I all act as .B.
    private static func pspacePair(_ modifier: Modifier) -> FieldPair {
        switch modifier {
        case .a: FieldPair(.a, .a)
        case .ab: FieldPair(.a, .b)
        case .ba: FieldPair(.b, .a)
        case .b, .f, .x, .i: FieldPair(.b, .b)
        }
    }

    // MARK: - Sandbox mutation

    /// Poke-the-core (ui-spec §6.1): overwrite one cell in place. This is the
    /// sanctioned sandbox edit — semantically it constructs a new engine whose
    /// initial state is the edited snapshot, with the cycle counter continuing.
    /// The caller (recorder) is responsible for treating this as a branch
    /// point in any recorded history.
    public mutating func poke(address: Int, instruction: Instruction) {
        core[config.norm(address)] = Self.normalized(instruction, for: config)
    }

    // The public API also accepts hand-built warriors. Enforce the same
    // field invariant for those cells as for assembled and edited code.
    private static func normalized(_ instruction: Instruction, for config: BattleConfig) -> Instruction {
        var normalized = instruction
        normalized.aValue = config.norm(normalized.aValue)
        normalized.bValue = config.norm(normalized.bValue)
        return normalized
    }

    // MARK: - Operand evaluation

    private struct ResolvedOperand {
        let pointer: Int       // offset from PC (0 for immediate)
        let snapshot: Instruction  // IRA / IRB
    }

    /// Resolve one operand per spec §5.1: predecrement before resolution,
    /// snapshot at the resolved address, postincrement after the snapshot.
    /// All side effects are committed to the live core immediately.
    private mutating func evaluateOperand(
        side: OperandSide, mode: AddressMode, raw: Int, pc: Int, events: inout [Event]
    ) -> ResolvedOperand {
        switch mode {
        case .immediate:
            // Pointer 0: the operand refers to the executing cell itself. The
            // value is already in the IR, so no coreRead is emitted.
            let snapshot = core[pc]
            events.append(.operandResolved(
                side: side, mode: mode, rawValue: raw,
                indirectionCell: nil, finalAddress: pc, snapshot: snapshot))
            return ResolvedOperand(pointer: 0, snapshot: snapshot)

        case .direct:
            let address = config.norm(pc + raw)
            let snapshot = core[address]
            events.append(.coreRead(address: address))
            events.append(.operandResolved(
                side: side, mode: mode, rawValue: raw,
                indirectionCell: nil, finalAddress: address, snapshot: snapshot))
            return ResolvedOperand(pointer: raw, snapshot: snapshot)

        default:
            let mid = config.norm(pc + raw)
            let fieldRef: FieldRef = mode.indirectsViaA ? .a : .b
            if mode.isPredecrement {
                let before = core[mid]
                var after = before
                after.setField(fieldRef, config.norm(after.field(fieldRef) - 1))
                core[mid] = after
                events.append(.coreWrite(address: mid, before: before, after: after, cause: .decrement))
            } else {
                // Plain indirect and postincrement both read the field pre-use.
                events.append(.coreRead(address: mid))
            }
            let pointer = raw + core[mid].field(fieldRef)
            let address = config.norm(pc + pointer)
            let snapshot = core[address]
            events.append(.coreRead(address: address))
            events.append(.operandResolved(
                side: side, mode: mode, rawValue: raw,
                indirectionCell: mid, finalAddress: address, snapshot: snapshot))
            if mode.isPostincrement {
                let before = core[mid]
                var after = before
                after.setField(fieldRef, config.norm(after.field(fieldRef) + 1))
                core[mid] = after
                events.append(.coreWrite(address: mid, before: before, after: after, cause: .increment))
            }
            return ResolvedOperand(pointer: pointer, snapshot: snapshot)
        }
    }
}
