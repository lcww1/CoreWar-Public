import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

/// The library's annotations make behavioral claims; these tests hold the
/// Redcode to them, in our own engine.
@MainActor
@Suite struct LibraryTests {

    private let config = BattleConfig(
        coreSize: 800, maxCycles: 8000, maxProcesses: 800,
        maxLength: 100, minSeparation: 20)

    private func soloEngine(_ entryID: String, at address: Int = 0) throws -> Engine {
        let entry = try #require(Library.entry(entryID))
        let warrior = try Assembler.assembleOrThrow(entry.source, config: config)
        let loaded = try Loader.place([warrior], config: config, addresses: [address])
        return Engine(config: config, warriors: loaded)
    }

    @Test func editionAndOriginTravelWithSourceAndAssembly() throws {
        let origins = ["imp": "Dewdney", "dwarf": "Dewdney", "gemini": "Dewdney",
                       "mice": "Chip Wendell", "seeker": "Scanner example", "fang": "Vampire example",
                       "impring": "Anders Ivner"]
        #expect(Set(Library.entries.map(\.id)) == Set(origins.keys))
        for entry in Library.entries {
            let metadata = Assembler.scanMetadata(entry.source)
            let expected = try #require(origins[entry.id])
            #expect(metadata.origin?.contains(expected) == true)
            #expect(Library.isBuiltIn(entry.source))
        }
        let sources = Library.entries.map(\.source) + [
            Scenarios.impSource, Scenarios.dwarfSource, Library.threeMarksSource,
            Library.scannerTemplate(stride: 7), Library.bomberTemplate(step: 4, splBombs: false),
            Library.replicatorTemplate(hop: 1361), try #require(Library.impRingTemplate(coreSize: 8000))
        ]
        for source in sources {
            let assembled = try Assembler.assembleOrThrow(source, config: .standard)
            #expect(assembled.metadata.author == "Core War project")
            #expect(assembled.metadata.origin != nil)
            let meta = Assembler.scanMetadata(LoadFile.text(for: assembled))
            #expect(meta.origin == assembled.metadata.origin)
        }
        #expect(Assembler.scanMetadata(Library.newWarriorTemplate(author: "Student")).author == "Student")
    }

    @Test func uneditedLegacyExampleRemainsClean() {
        let oldImp = """
        ;redcode-94
        ;name Imp
        ;author A. K. Dewdney
        ;strategy Copies itself one cell ahead, forever. Can Dwarf's bombs catch it?

                ORG imp
        imp     MOV.I   $0, $1          ; copy this whole cell into the next one
                END
        """
        #expect(Library.isBuiltIn(oldImp))
        #expect(!Library.isBuiltIn(oldImp + "\n; student note"))
    }

    @Test func allEntriesAssembleUnderAllPresets() throws {
        for preset in [BattleConfig.standard, .tiny] {
            for entry in Library.entries {
                let result = Assembler.assemble(entry.source, config: preset)
                #expect(result.warrior != nil, "\(entry.name) failed under core \(preset.coreSize): \(result.errors)")
            }
        }
        // Nano's maxLength (5) only fits the smallest warriors; imp must work.
        #expect(Assembler.assemble(
            Library.entry("imp")!.source, config: .nano).warrior != nil)
    }

    @Test func geminiHopsIntoItsCopies() throws {
        var engine = try soloEngine("gemini")
        // One generation: 9 cells × 5 steps + SUB + computed JMP ≈ 47 steps.
        _ = engine.run(maxSteps: 60)
        #expect(engine.aliveCount == 1)
        let copier = engine.core[2]
        let copyRegion = (95...115).map { engine.core[$0] }
        #expect(copyRegion.contains(copier))
        // Execution has genuinely moved into the first copy.
        #expect(engine.queues[0].front.map { (100...115).contains($0) } == true)
        // Long-run: keeps hopping (and wrapping the 800-cell ring) alive.
        _ = engine.run(maxSteps: 2000)
        #expect(engine.aliveCount == 1)
    }

    @Test func miceMultiplies() throws {
        var engine = try soloEngine("mice")
        _ = engine.run(maxSteps: 4000)
        #expect(engine.aliveCount == 1)
        #expect(engine.queues[0].count > 4, "expected a growing brood, got \(engine.queues[0].count)")
    }

    @Test func impRingLaunchesThreeSustainedHeads() throws {
        var engine = try soloEngine("impring")
        _ = engine.run(maxSteps: 5)  // launcher: MOV, MOV, SPL, SPL, JMP
        #expect(engine.queues[0].count == 3)
        // The ring must sustain itself: after thousands of steps all three
        // heads still march (each head's next cell paved by the one behind).
        _ = engine.run(maxSteps: 4000)
        #expect(engine.aliveCount == 1)
        #expect(engine.queues[0].count == 3)
    }

    @Test func seekerFindsAndKillsAVisibleTarget() throws {
        let seeker = try Assembler.assembleOrThrow(
            Library.entry("seeker")!.source, config: config)
        // A visible sitting duck (non-zero b-field) on the scan grid:
        // scans hit ptr(0) + 12 + 7k → 40 is hit on the 5th probe.
        let victim = try Assembler.assembleOrThrow(
            ";name Duck\nJMP $0, #5", config: config)
        let loaded = try Loader.place(
            [seeker, victim], config: config, addresses: [0, 40])
        var engine = Engine(config: config, warriors: loaded)
        _ = engine.run(maxSteps: 200)
        let outcome = engine.outcome
        #expect(outcome?.reason == .lastStanding)
        #expect(outcome?.survivors == [0])
    }

    @Test func fangCapturesWithoutKilling() throws {
        let config = BattleConfig.standard
        let fang = try Assembler.assembleOrThrow(
            Library.entry("fang")!.source, config: config)
        // The trap lesson's seed 37, translated so Fang starts at zero.
        let victim = try Assembler.assembleOrThrow(Scenarios.impSource, config: config)
        let loaded = try Loader.place(
            [fang, victim], config: config, addresses: [0, 3075])
        var engine = Engine(config: config, warriors: loaded)
        let pitAddress = 1
        var last: Opcode?
        var captured = false
        for _ in 0..<6000 {
            guard let record = engine.step() else { break }
            guard record.warrior == 1 else { continue }
            if last == .jmp, record.pc == pitAddress, record.instruction.opcode == .spl {
                captured = true
                break
            }
            last = record.instruction.opcode
        }
        #expect(captured)
        #expect(engine.alive[1])
        // Every thrown fang must AIM AT THE PIT — the original shipped with
        // its offset written to the wrong field, making fangs wild teleporters
        // that this capture check alone failed to catch (a lucky bounce chain
        // still landed in the pit).
        var thrownFangs = 0
        for address in 8..<engine.config.coreSize where engine.core[address].opcode == .jmp {
            let target = (address + engine.core[address].aValue) % engine.config.coreSize
            #expect(target == pitAddress, "fang at \(address) aims at \(target), not the pit")
            thrownFangs += 1
        }
        #expect(thrownFangs > 3, "expected several thrown fangs on the grid")
    }

    @Test func templatesAssembleAcrossKnobRanges() {
        for step in [2, 3, 4, 5, 17, 100] {
            for spl in [false, true] {
                let source = Library.bomberTemplate(step: step, splBombs: spl)
                let result = Assembler.assemble(source, config: .standard)
                #expect(result.warrior != nil, "bomber s\(step) spl:\(spl): \(result.errors)")
            }
        }
        for stride in [3, 7, 12, 99] {
            #expect(Assembler.assemble(
                Library.scannerTemplate(stride: stride), config: .standard).warrior != nil)
        }
        for hop in [200, 1361, 3999] {
            #expect(Assembler.assemble(
                Library.replicatorTemplate(hop: hop), config: .standard).warrior != nil)
        }
        // 3-head spacing on the standard core is the classic 2667.
        let ring3 = Library.impRingTemplate(coreSize: 8000)
        #expect(ring3?.contains("EQU     2667") == true)
        #expect(Assembler.assemble(ring3 ?? "", config: .standard).warrior != nil)
    }

    @Test func templateRingSustainsItsHeads() throws {
        let source = try #require(Library.impRingTemplate(coreSize: config.coreSize))
        let warrior = try Assembler.assembleOrThrow(source, config: config)
        let loaded = try Loader.place([warrior], config: config, addresses: [0])
        var engine = Engine(config: config, warriors: loaded)
        _ = engine.run(maxSteps: 3000)
        #expect(engine.aliveCount == 1)
        #expect(engine.queues[0].count == 3)
    }

    @Test func watchpointsClearInOneGoAndRevealPinsCells() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        session.toggleWatch(100)
        session.toggleWatch(200)
        session.toggleWatch(300)
        #expect(session.watchedCells.count == 3)
        session.revealCell(200)
        #expect(session.pinnedCell == 200)
        #expect(session.render.pulses.last?.address == 200)
        session.clearWatchpoints()
        #expect(session.watchedCells.isEmpty)
    }

    @Test func locateWarriorPulsesItsProcessPositions() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        // Clear the starting markers by scrubbing to the initial state.
        session.stepOnce()
        session.stepBack()
        #expect(session.render.pulses.isEmpty)
        session.locateWarrior(1)
        #expect(session.render.pulses.count == 1)  // one process, one pulse
        #expect(session.render.pulses.first?.warrior == 1)
        #expect(session.render.pulses.first?.address == session.slots[1].loadAddress)
        session.locateWarrior(99)                  // invalid id: no crash, no pulse
        #expect(session.render.pulses.count == 1)
    }

    @Test func selectionFollowsRosterChanges() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        #expect(session.selectedWarrior == 0)
        session.addWarrior()
        #expect(session.selectedWarrior == 2)      // new slot selected
        session.selectedWarrior = 1
        session.removeWarrior(at: 2)
        #expect(session.selectedWarrior == 1)      // untouched, still valid
        session.removeWarrior(at: 1)
        #expect(session.selectedWarrior == 0)      // clamped after shrink
        session.selectedWarrior = 99
        #expect(session.selectedWarrior == 0)      // didSet guard clamps
        session.loadSource(Library.entry("mice")!.source, intoSlot: 0)
        #expect(session.selectedWarrior == 0)
        #expect(session.warriorNames[0] == "Mice") // load selects its target
    }

    @Test func reorderingWarriorsRemapsSelectionAndClearsMatch() async throws {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        session.addWarrior(source: Library.entry("mice")!.source)   // [Dwarf, Imp, Mice]
        session.selectedWarrior = 1                                  // Imp
        // Drag Mice (index 2) to the top.
        session.moveWarriors(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        #expect(session.warriorNames == ["Mice", "Dwarf", "Imp"])
        #expect(session.slots.map(\.id) == [0, 1, 2])               // reindexed
        #expect(session.selectedWarrior == 2)                        // still Imp
        #expect(session.warriorNames[session.selectedWarrior] == "Imp")
        #expect(session.phase == .loaded)                            // reloaded
        // Match tallies from the old order don't survive a reorder.
        session.matchRounds = 2
        _ = try await finishedMatch(session)
        session.moveWarriors(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(session.match == nil)
    }

    @Test func removingBelowSelectionKeepsSameWarriorSelected() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        session.addWarrior(source: Library.entry("mice")!.source)  // slot 2: Mice
        session.selectedWarrior = 1                                 // Imp
        session.removeWarrior(at: 0)                                // remove Dwarf
        // Selection must follow the warrior (Imp), not the number.
        #expect(session.selectedWarrior == 0)
        #expect(session.warriorNames[session.selectedWarrior] == "Imp")
    }

    @Test func failedReloadClearsPostMortemAndBattleGhost() {
        let session = BattleSession()
        session.config = config
        session.slots[0].source = """
        ;name Sniper
        MOV.I $2, $400
        JMP 0
        DAT #7, #7
        """
        session.slots[1].source = ";name Victim\nJMP 0"
        session.slots[0].pinnedAddress = 0
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        session.stepOnce()
        session.stepOnce()  // victim dies → post-mortem built (warrior 1)
        #expect(session.postMortem?.warrior == 1)
        // Corrupt the survivor's source, then remove the victim: the reload
        // fails, and the stale post-mortem (warrior index 1, roster size 1)
        // must not survive to crash the inspector.
        session.slots[0].source = "FROB 1, 2"
        session.removeWarrior(at: 1)
        #expect(session.phase == .setup)
        #expect(session.postMortem == nil)
        #expect(session.lastRecord == nil)
        #expect(session.render.coreSize == 0)  // blanked → placeholder shows
        #expect(session.warriorNames.count == 1)
    }

    @Test func warriorCyclingWrapsInBothDirections() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        session.addWarrior(source: Library.entry("gemini")!.source)  // 3 warriors
        session.selectedWarrior = 2
        session.selectNextWarrior()
        #expect(session.selectedWarrior == 0)   // wraps forward
        session.selectPreviousWarrior()
        #expect(session.selectedWarrior == 2)   // wraps backward
        session.selectNextWarrior()
        session.selectNextWarrior()
        #expect(session.selectedWarrior == 1)
    }

    @Test func failedLoadNamesTheFailingWarrior() {
        // Mice (14 cells) is legitimately illegal under Nano's maxLength 5:
        // the error must say "Mice", not "Warrior 2", and the roster keeps
        // the metadata name even though assembly failed.
        let session = BattleSession()
        session.config = .nano
        session.slots[0].source = Library.entry("imp")!.source
        session.slots[1].source = Library.entry("mice")!.source
        session.loadBattle()
        #expect(session.phase == .setup)
        #expect(session.warriorNames[1] == "Mice")
        #expect(session.loadError?.contains("Mice:") == true)
        #expect(session.assembles(Library.entry("mice")!.source) == false)
        #expect(session.assembles(Library.entry("imp")!.source) == true)
    }

    @Test func rosterGrowsAndShrinksWithReindexing() {
        let session = BattleSession()
        session.config = config
        session.loadBattle()
        session.addWarrior()
        #expect(session.slots.count == 3)
        #expect(session.slots.map(\.id) == [0, 1, 2])
        #expect(session.engine?.warriors.count == 3)
        session.removeWarrior(at: 0)
        #expect(session.slots.count == 2)
        #expect(session.slots.map(\.id) == [0, 1])
        #expect(session.slots[0].displayName == "Imp")  // former slot 1 moved up
        while session.canAddWarrior { session.addWarrior() }
        #expect(session.slots.count == 8)
        #expect(session.engine?.warriors.count == 8)
    }

    @Test func scenarioApplicationLoadsPairing() {
        let session = BattleSession()
        session.config = config
        let scenario = Library.scenarios.first { $0.id == "the-trap" }!
        session.applyScenario(scenario)
        #expect(session.phase == .loaded)
        #expect(session.warriorNames == ["Fang", "Imp"])
        #expect(session.seed == scenario.seed)
    }

    @Test func scenariosReferenceRealWarriors() {
        for scenario in Library.scenarios {
            for id in scenario.warriorIDs {
                #expect(Library.entry(id) != nil, "\(scenario.title) references unknown warrior \(id)")
            }
        }
    }

    @Test func fieldGuideExplainsCompareAndWorksInNano() throws {
        let original = Library.threeMarksSource
        #expect(Library.isBuiltIn(original))
        #expect(!Library.isBuiltIn(original.replacingOccurrences(of: "#37", with: "#38")))
        let changed = original.replacingOccurrences(of: ";redcode-84", with: ";redcode-94")
        let fixed = changed.replacingOccurrences(of: "CMP 1, #33", with: "SNE.B $1, #33")
        for config in [BattleConfig.nano, .tiny, .standard] {
            let example = try Assembler.assembleOrThrow(original, config: config)
            let translation = try Assembler.assembleOrThrow(Library.threeMarksTranslation, config: config)
            let corrected = try Assembler.assembleOrThrow(fixed, config: config)
            #expect(example.code == translation.code)
            #expect(example.code == corrected.code)
            let modern = try Assembler.assembleOrThrow(changed, config: config)
            for (warrior, offsets) in [(example, [12, 20, 28]), (modern, [12])] {
                // Force the marks to wrap, even on the smallest board.
                let start = config.coreSize - 10
                let loaded = try Loader.place([warrior], config: config, addresses: [start])
                var engine = Engine(config: config, warriors: loaded)
                for _ in 0..<12 where engine.outcome == nil { _ = engine.step() }
                #expect(engine.aliveCount == 0)
                let marks = engine.core.indices.filter { engine.core[$0].bValue == 37 }
                #expect(marks == offsets.map { config.norm(start + $0) })
            }
        }
    }

    @Test func immediateMovePreservesOpcode() throws {
        let exercise = try Assembler.assembleOrThrow(Library.threeMarksSource, config: .standard)
        let immediate = try Assembler.assembleOrThrow(";redcode-84\nMOV #7, 1\nJMP 0", config: .standard)
        let loaded = try Loader.place([immediate, exercise], config: .standard, addresses: [0, 4000])
        var engine = Engine(config: .standard, warriors: loaded)
        _ = engine.step()
        #expect(engine.core[1].opcode == .jmp)
        #expect(engine.core[1].bValue == 7)
    }

    @Test func incompatiblePairDoesNotDisplaceEditorsOrTimeline() throws {
        let s = BattleSession()
        s.applyPreset(.nano)
        s.stepOnce()
        s.slots[0].source = ";name New idea\nMOV"
        let before = s.slots.map(\.source)
        let engine = s.engine
        s.loadPair(try #require(Library.entry("mice")), try #require(Library.entry("dwarf")))
        #expect(s.loadError != nil)
        #expect(s.slots.map(\.source) == before)
        #expect(s.engine == engine)
        #expect(s.position == 1)
        #expect(s.recoveredDrafts.isEmpty)
    }
}
