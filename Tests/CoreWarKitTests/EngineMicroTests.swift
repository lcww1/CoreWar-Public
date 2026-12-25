import Testing
@testable import CoreWarKit

@Suite struct ClassicBehaviorTests {
    @Test func impWalksForever() throws {
        var engine = try makeEngine([(impSource, 0)])
        let imp = inst(.mov, .i, .direct, 0, .direct, 1)
        var records: [StepRecord] = []
        for _ in 0..<5 { records.append(try stepRequired(&engine)) }
        #expect(records.map(\.pc) == [0, 1, 2, 3, 4])
        for address in 0...5 { #expect(engine.core[address] == imp) }
        #expect(engine.queues[0].toArray() == [5])
    }

    @Test func impSoloSurvivesToCycleLimit() throws {
        var config = testConfig
        config.maxCycles = 50
        var engine = try makeEngine([(impSource, 0)], config: config)
        let records = engine.run()
        #expect(records.count == 50)
        let outcome = try #require(engine.outcome)
        #expect(outcome.reason == .cycleLimit)
        #expect(outcome.survivors == [0])
        #expect(engine.step() == nil)
    }

    @Test func dwarfBombingCadence() throws {
        var engine = try makeEngine([(dwarfSource, 0)])
        _ = engine.run(maxSteps: 6)  // two full ADD/MOV/JMP loops
        #expect(engine.core[7] == inst(.dat, .f, .immediate, 0, .immediate, 4))
        #expect(engine.core[11] == inst(.dat, .f, .immediate, 0, .immediate, 8))
        // Dwarf's own code is intact.
        #expect(engine.core[0].opcode == .add)
        #expect(engine.core[1].opcode == .mov)
        #expect(engine.core[2].opcode == .jmp)
    }

    @Test func dwarfResolutionChainIsReported() throws {
        var engine = try makeEngine([(dwarfSource, 0)])
        _ = engine.step()
        let movRecord = try stepRequired(&engine)  // MOV.I $2, @2 at pc 1
        let resolved = movRecord.events.contains { event in
            if case .operandResolved(.b, .bIndirect, 2, let mid, let final, _) = event {
                return mid == 3 && final == 7
            }
            return false
        }
        #expect(resolved)
    }

    @Test func immediateOperandResolvesToSelf() throws {
        var engine = try makeEngine([("DAT #1, #2", 0)])
        let record = try stepRequired(&engine)
        let resolved = record.events.contains { event in
            if case .operandResolved(.a, .immediate, _, nil, let final, _) = event {
                return final == 0
            }
            return false
        }
        #expect(resolved)
    }
}

@Suite struct PipelineSemanticsTests {
    @Test func evaluationOrderWithPredecrement() throws {
        // MOV <1, 1 (→ MOV.I): A's predecrement commits before A's snapshot,
        // and before B evaluates — spec §5.1's buffered-pipeline test.
        var engine = try makeEngine([("""
        MOV <1, 1
        DAT #0, #5
        """, 0)])
        let record = try stepRequired(&engine)
        // Predecrement: cell 1's b-field 5→4; A resolves to cell 5 (background);
        // MOV.I then overwrites cell 1 with the background instruction.
        #expect(engine.core[1] == .background)
        let writes = record.events.compactMap { event -> (Int, Instruction, Instruction, WriteCause)? in
            if case .coreWrite(let a, let b, let c, let d) = event { return (a, b, c, d) }
            return nil
        }
        #expect(writes.count == 2)
        #expect(writes[0].0 == 1 && writes[0].3 == .decrement)
        #expect(writes[0].2 == inst(.dat, .f, .immediate, 0, .immediate, 4))
        #expect(writes[1].0 == 1 && writes[1].3 == .moveDest)
    }

    @Test func postincrementVisibleToBOperand() throws {
        var engine = try makeEngine([("""
        MOV.AB }1, *1
        DAT #2, #0
        DAT 0, 0
        DAT #77, #0
        DAT 0, 0
        """, 0)])
        _ = engine.step()
        #expect(engine.core[1].aValue == 3)   // postincremented
        #expect(engine.core[4].bValue == 77)  // B resolved via the *incremented* field
        #expect(engine.core[3] == inst(.dat, .f, .immediate, 77, .immediate, 0))
    }

    @Test func splQueuesContinuationThenTarget() throws {
        // ⚠︎VERIFY V3: PC+1 first, then the split target.
        var engine = try makeEngine([("""
        SPL 2
        JMP 0
        JMP 0
        """, 0)])
        var records = [try stepRequired(&engine)]
        #expect(engine.queues[0].toArray() == [1, 2])
        records.append(try stepRequired(&engine))
        records.append(try stepRequired(&engine))
        #expect(records.map(\.pc) == [0, 1, 2])
    }

    @Test func splAtProcessCapDropsTarget() throws {
        var config = testConfig
        config.maxProcesses = 2
        var engine = try makeEngine([("""
        SPL 2
        SPL 2
        JMP 0
        """, 0)], config: config)
        _ = engine.step()
        #expect(engine.queues[0].toArray() == [1, 2])
        let record = try stepRequired(&engine)
        let dropped = record.events.contains { event in
            if case .taskDropped(0, 3) = event { return true }
            return false
        }
        #expect(dropped)
        #expect(engine.queues[0].toArray() == [2, 2])
    }

    @Test func divByZeroKillsButNonZeroPairStillWrites() throws {
        // ⚠︎VERIFY V4.
        var engine = try makeEngine([("""
        DIV.F 1, 2
        DAT #0, #2
        DAT #9, #8
        """, 0)])
        let record = try stepRequired(&engine)
        #expect(engine.core[2] == inst(.dat, .f, .immediate, 9, .immediate, 4))
        var sawWrite = false
        var writeBeforeDeath = false
        for event in record.events {
            if case .coreWrite = event { sawWrite = true }
            if case .processDied(0, 0, .divideByZero) = event { writeBeforeDeath = sawWrite }
        }
        #expect(writeBeforeDeath)
        let outcome = try #require(engine.outcome)
        #expect(outcome.survivors.isEmpty)  // solo warrior died
    }

    @Test func modOpcode() throws {
        var engine = try makeEngine([("""
        MOD.B 1, 2
        DAT #0, #3
        DAT #0, #8
        """, 0)])
        _ = engine.step()
        #expect(engine.core[2].bValue == 2)  // 8 mod 3
    }

    @Test func datOperandsStillEvaluateWithSideEffects() throws {
        var engine = try makeEngine([("""
        DAT <1, <2
        DAT 0, 9
        DAT 0, 9
        """, 0)])
        let record = try stepRequired(&engine)
        #expect(engine.core[1].bValue == 8)
        #expect(engine.core[2].bValue == 8)
        let died = record.events.contains { event in
            if case .processDied(0, 0, .executedDAT) = event { return true }
            return false
        }
        #expect(died)
    }

    @Test func jmzJumpsOnlyWhenAllTestedFieldsZero() throws {
        var zero = try makeEngine([("JMZ.F 3, 1\nDAT 0, 0", 0)])
        _ = zero.step()
        #expect(zero.queues[0].toArray() == [3])

        var nonzero = try makeEngine([("JMZ.F 3, 1\nDAT 0, 5", 0)])
        _ = nonzero.step()
        #expect(nonzero.queues[0].toArray() == [1])
    }

    @Test func jmnJumpsUnlessAllTestedFieldsZero() throws {
        // ⚠︎VERIFY V5: "not all zero", not "all non-zero".
        var mixed = try makeEngine([("JMN.F 3, 1\nDAT 0, 5", 0)])
        _ = mixed.step()
        #expect(mixed.queues[0].toArray() == [3])

        var zero = try makeEngine([("JMN.F 3, 1\nDAT 0, 0", 0)])
        _ = zero.step()
        #expect(zero.queues[0].toArray() == [1])
    }

    @Test func djnDecrementsThenTests() throws {
        var jumps = try makeEngine([("DJN 2, 1\nDAT #0, #2", 0)])
        let record = try stepRequired(&jumps)
        #expect(jumps.core[1].bValue == 1)
        #expect(jumps.queues[0].toArray() == [2])
        let wroteDecrement = record.events.contains { event in
            if case .coreWrite(1, _, _, .decrement) = event { return true }
            return false
        }
        #expect(wroteDecrement)

        var falls = try makeEngine([("DJN 2, 1\nDAT #0, #1", 0)])
        _ = falls.step()
        #expect(falls.core[1].bValue == 0)
        #expect(falls.queues[0].toArray() == [1])
    }

    // ⚠︎UNVERIFIABLE (no pMARS referent): DJZ/JMG semantics come from the
    // May 1984 Scientific American column alone (engine-spec §6).

    @Test func djzDecrementsThenJumpsOnZero() throws {
        // DJN's exact inverse: 1 → 0 jumps...
        var jumps = try makeEngine([("DJZ 2, 1\nDAT #0, #1", 0)])
        let record = try stepRequired(&jumps)
        #expect(jumps.core[1].bValue == 0)
        #expect(jumps.queues[0].toArray() == [2])
        let wroteDecrement = record.events.contains { event in
            if case .coreWrite(1, _, _, .decrement) = event { return true }
            return false
        }
        #expect(wroteDecrement)

        // ...and 2 → 1 falls through.
        var falls = try makeEngine([("DJZ 2, 1\nDAT #0, #2", 0)])
        _ = falls.step()
        #expect(falls.core[1].bValue == 1)
        #expect(falls.queues[0].toArray() == [1])
    }

    @Test func jmgJumpsOnNonzero() throws {
        // "Greater than zero" read as non-zero (values unsigned mod M).
        var jumps = try makeEngine([("JMG 3, 1\nDAT 0, 5", 0)])
        _ = jumps.step()
        #expect(jumps.queues[0].toArray() == [3])

        var falls = try makeEngine([("JMG 3, 1\nDAT 0, 0", 0)])
        _ = falls.step()
        #expect(falls.queues[0].toArray() == [1])
    }

    @Test func djzStepUnstepRestoresState() throws {
        var engine = try makeEngine([("DJZ 2, 1\nDAT #0, #1", 0)])
        let pristine = engine
        let record = try stepRequired(&engine)
        engine.unstep(record)
        #expect(engine == pristine)
    }

    @Test func seqDotIComparesWholeInstructions() throws {
        var differs = try makeEngine([("""
        SEQ.I 1, 2
        MOV.A $1, $1
        MOV.B $1, $1
        """, 0)])
        _ = differs.step()
        #expect(differs.queues[0].toArray() == [1])  // modifier differs → no skip

        var matches = try makeEngine([("""
        SEQ.I 1, 2
        MOV.A $1, $1
        MOV.A $1, $1
        """, 0)])
        _ = matches.step()
        #expect(matches.queues[0].toArray() == [2])  // skip = PC+2
    }

    @Test func sltIsUnsigned() throws {
        // -1 normalizes to M-1, which is large, not small (spec §2).
        var big = try makeEngine([("SLT #-1, 1\nDAT #0, #5", 0)])
        _ = big.step()
        #expect(big.queues[0].toArray() == [1])  // no skip

        var small = try makeEngine([("SLT #3, 1\nDAT #0, #5", 0)])
        _ = small.step()
        #expect(small.queues[0].toArray() == [2])  // skip
    }

    @Test func addressingWrapsAroundCoreEdge() throws {
        var engine = try makeEngine([("MOV.I $0, $2", testConfig.coreSize - 1)])
        _ = engine.step()
        #expect(engine.core[1] == inst(.mov, .i, .direct, 0, .direct, 2))
    }

    @Test func ldpStpDotFActsAsDotB() throws {
        // V8 pMARS-confirmed: LDP/STP with .F/.X/.I execute as .B.
        var config = testConfig
        config.pspaceEnabled = true
        var engine = try makeEngine([("""
        STP.F 1, 2
        DAT #0, #9
        DAT #0, #5
        JMP 0
        """, 0)], config: config)
        _ = engine.step()
        // .F as .B: value = source b-field (9), index = target b-field (5).
        #expect(engine.pspaces[0][5] == 9)
        #expect(engine.pspaces[0].filter { $0 != 0 }.count <= 2)  // cell 0 seed + our write
    }

    @Test func pspaceCellZeroStartsAsCoreSizeMinusOne() throws {
        // V11a pMARS-confirmed: round-1 cell 0 = CORESIZE-1 ("no previous result").
        let engine = try makeEngine([(impSource, 0)])
        #expect(engine.pspaces[0][0] == testConfig.coreSize - 1)
        #expect(engine.pspaces[0][1] == 0)
    }

    @Test func pspaceStoreAndLoad() throws {
        var config = testConfig
        config.pspaceEnabled = true
        var engine = try makeEngine([("""
        STP.AB #42, #7
        LDP.AB #7, 2
        JMP 0
        DAT 0, 0
        """, 0)], config: config)
        let store = try stepRequired(&engine)
        #expect(engine.pspaces[0][7] == 42)
        let wrote = store.events.contains { event in
            if case .pspaceWrite(0, 7, 0, 42) = event { return true }
            return false
        }
        #expect(wrote)
        _ = engine.step()
        #expect(engine.core[3].bValue == 42)
    }
}

@Suite struct SchedulingTests {
    @Test func warriorsAlternateAndTieAtCycleLimit() throws {
        var config = testConfig
        config.maxCycles = 10
        var engine = try makeEngine([(impSource, 0), (impSource, 400)], config: config)
        let records = engine.run()
        #expect(records.count == 20)  // 10 passes × 2 warriors (⚠︎VERIFY V1)
        #expect(records.map(\.warrior) == Array(repeating: [0, 1], count: 10).flatMap { $0 })
        #expect(records[0].cycle == 0)
        #expect(records[19].cycle == 9)
        let outcome = try #require(engine.outcome)
        #expect(outcome.reason == .cycleLimit)
        #expect(outcome.survivors == [0, 1])
        #expect(outcome.cycle == 10)
    }

    @Test func lastWarriorStandingWins() throws {
        var engine = try makeEngine([(impSource, 0), ("DAT #0, #0", 400)])
        let records = engine.run()
        #expect(records.count == 2)
        let final = records[1]
        var sawDeath = false
        var sawElimination = false
        var sawEnd = false
        for event in final.events {
            if case .processDied(1, 400, .executedDAT) = event { sawDeath = true }
            if case .warriorEliminated(1, 0) = event { sawElimination = true }
            if case .roundEnded(.lastStanding, [0], 0) = event { sawEnd = true }
        }
        #expect(sawDeath && sawElimination && sawEnd)
        let outcome = try #require(engine.outcome)
        #expect(outcome.reason == .lastStanding)
        #expect(outcome.survivors == [0])
        #expect(engine.step() == nil)
    }

    @Test func eliminatedWarriorIsSkippedInLaterCycles() throws {
        var config = testConfig
        config.maxCycles = 5
        var engine = try makeEngine([("DAT #0, #0", 0), (impSource, 400), (impSource, 600)], config: config)
        let records = engine.run()
        // W0 dies on the very first step; W1 and W2 then alternate.
        #expect(records[0].warrior == 0)
        #expect(records.dropFirst().map(\.warrior) == Array(repeating: [1, 2], count: 5).flatMap { $0 }.dropLast(0))
        let outcome = try #require(engine.outcome)
        #expect(outcome.reason == .cycleLimit)
        #expect(outcome.survivors == [1, 2])
    }
}
