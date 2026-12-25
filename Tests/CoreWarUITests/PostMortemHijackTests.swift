import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

/// Control-flow-hijack attribution in the post-mortem: when an overwritten
/// cell — not the fatal cell — is what steered the victim to its death, the
/// rewrite must be credited. Found in play: a replicator's wrapped copy laid
/// its leap-JMP over Dwarf's loop cell, aimed at a not-yet-written next-copy
/// entry; Dwarf executed the leap early, died on virgin core, and the
/// post-mortem blamed nobody.
@MainActor
@Suite struct PostMortemHijackTests {

    private func hijackConfig() -> BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 8000, maxProcesses: 800,
                     maxLength: 100, minSeparation: 20)
    }

    /// Dwarf pinned at 0; the second warrior pinned at 400 with `bomb` as
    /// what it plants into Dwarf's MOV cell (address 1 = 400 - 399).
    private func session(planting bomb: String) -> BattleSession {
        let session = BattleSession()
        session.config = hijackConfig()
        session.slots[0].source = Scenarios.dwarfSource
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = """
            ;name Hijacker
                    ORG s
            s       MOV.I $b, $-399     ; plant the bomb into address 1
                    JMP $0              ; then spin forever
            b       \(bomb)
            """
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        return session
    }

    private func stepToDeath(_ session: BattleSession, maxSteps: Int = 80) {
        var steps = 0
        while session.postMortem == nil, steps < maxSteps {
            session.stepOnce()
            steps += 1
        }
    }

    @Test func hijackNamesTheRedirectPlanter() throws {
        let session = session(planting: "JMP $93, $0")
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 94)  // planted JMP at 1 targets 1 + 93
        // The fatal cell is virgin background — no plant there to report.
        #expect(pm.plantedStep == nil)
        #expect(pm.plantedBy == nil)
        #expect(pm.pokedStep == nil)
        // But the redirecting cell is attributed: the hijacker's write.
        #expect(pm.hijackPC == 1)
        #expect(pm.hijackedBy == 1)
        #expect(pm.hijackStep == 1)  // c0: step 0 Dwarf, step 1 hijacker's MOV
        #expect(pm.hijackPokedStep == nil)
        #expect(pm.hijackInstruction?.description == "JMP.B $93, $0")
    }

    @Test func jumpToHijackLandsJustAfterTheRewrite() throws {
        let session = session(planting: "JMP $93, $0")
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        let hijackStep = try #require(pm.hijackStep)
        session.jumpToHijack()
        #expect(session.position == hijackStep + 1)
        // The planted redirect is in place at that moment.
        #expect(session.engine?.core[1].description == "JMP.B $93, $0")
    }

    /// A genuinely planted fatal cell is the classic bomb kill: plant
    /// attribution fires, hijack must stay silent (the victim reached the
    /// bomb by its own unmodified code).
    @Test func plantedFatalCellReportsNoHijack() throws {
        let session = session(planting: "DAT #0, #0")
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 1)  // died ON the planted DAT itself
        #expect(pm.plantedBy == 1)
        #expect(pm.plantedStep != nil)
        #expect(pm.hijackPC == nil)
        #expect(pm.hijackedBy == nil)
        #expect(pm.hijackStep == nil)
    }

    /// Dying on your own original DAT (fell through into it) is not a
    /// hijack — nobody rewrote anything.
    @Test func ownCodeDeathReportsNoHijack() throws {
        let session = BattleSession()
        session.config = hijackConfig()
        session.slots[0].source = """
            ;name Faller
                    ORG s
            s       NOP $0, $0          ; one harmless step...
                    DAT #0, #0          ; ...then face-plants into its own DAT
            """
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 1)
        #expect(pm.plantedBy == nil)
        #expect(session.originalCodeOwner(of: pm.fatalPC) == 0)
        #expect(pm.hijackPC == nil)
        #expect(pm.hijackStep == nil)
        #expect(pm.hijackPokedStep == nil)
    }

    /// A wild jump caused by the victim's OWN earlier write is reported —
    /// when nothing else explains the death site, "it hijacked itself" is
    /// the best available diagnosis (the drifted-Gemini death mode).
    @Test func selfHijackReportedWhenFatalCellUnexplained() throws {
        let session = BattleSession()
        session.config = hijackConfig()
        session.slots[0].source = """
            ;name SelfSaboteur
                    ORG s
            s       MOV.I $b, $3        ; lay my leap just past my code...
                    JMP $2              ; ...hop onto it...
            b       JMP $200, $0        ; ...and leap 200 cells into the void
            """
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 203)  // 3 + 200, virgin background
        #expect(pm.plantedBy == nil)
        #expect(pm.hijackPC == 3)
        #expect(pm.hijackedBy == 0)  // its own write
        #expect(pm.hijackStep == 0)
    }

    /// The suppression rule: a replicator executing its self-made trail onto
    /// an enemy's planted bomb dies to the BOMB — its own routine copying
    /// must not be reported as self-sabotage.
    @Test func impDyingOnPlantedBombReportsNoSelfHijack() throws {
        let session = BattleSession()
        session.config = hijackConfig()
        session.slots[0].source = Scenarios.impSource
        session.slots[0].pinnedAddress = 0
        // Timing matters: the imp paves cell 5 itself on cycle 4 (executing
        // cell 4 writes 5), so the DAT must land AFTER that write and before
        // the imp's cycle-5 execution — the sniper (moving second) fires on
        // cycle 4 exactly.
        session.slots[1].source = """
            ;name Sniper
                    ORG s
            s       NOP $0, $0          ; c0
                    NOP $0, $0          ; c1
                    NOP $0, $0          ; c2
                    NOP $0, $0          ; c3
                    MOV.I $b, $-399     ; c4: DAT into cell 5 (404 - 399)
                    JMP $0
            b       DAT #0, #0
            """
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 5)
        #expect(pm.plantedBy == 1)  // the bomb is fully attributed...
        // ...and the imp's own copy-writing (cell 4, self-written) is not
        // misreported as a hijack.
        #expect(pm.hijackPC == nil)
        #expect(pm.hijackedBy == nil)
    }

    /// A poke that rewrites the victim's loop cell is a user-made hijack:
    /// "your edit sent it there", not an enemy attribution.
    @Test func pokeHijackAttributesTheEdit() throws {
        let session = BattleSession()
        session.config = hijackConfig()
        session.slots[0].source = Scenarios.dwarfSource
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        let redirect = try session.parseInstruction("JMP $93").get()
        session.poke(address: 1, instruction: redirect)
        stepToDeath(session)
        let pm = try #require(session.postMortem)
        #expect(pm.warrior == 0)
        #expect(pm.fatalPC == 94)
        #expect(pm.plantedBy == nil)
        #expect(pm.hijackPC == 1)
        #expect(pm.hijackedBy == nil)
        #expect(pm.hijackStep == nil)
        #expect(pm.hijackPokedStep == 0)
        #expect(pm.hijackInstruction?.description == "JMP.B $93, $0")
    }

    @Test func aFieldWriteFollowedByFallThroughIsNotARedirect() throws {
        let s = BattleSession()
        s.config = hijackConfig()
        s.slots[0].source = "NOP 0\nNOP 0\nDAT 0,0"
        s.slots[0].pinnedAddress = 0
        s.slots[1].source = "MOV.AB #5, -19\nJMP 0"
        s.slots[1].pinnedAddress = 20
        s.loadBattle()
        stepToDeath(s)
        let report = try #require(s.postMortem)
        #expect(report.fatalPC == 2)
        #expect(report.hijackPC == nil)
    }
}
