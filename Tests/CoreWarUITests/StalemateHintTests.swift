import Testing
import Foundation
@testable import CoreWarUI
@testable import CoreWarKit

/// The advisory stalemate hint: all surviving armies at the process cap and
/// nothing dead for 5,000 cycles ⇒ almost certainly the cycle-limit tie.
/// Heuristic only — it must defer to the stasis proof, never end the round,
/// and vanish the moment saturation breaks or deaths resume.
@MainActor
@Suite struct StalemateHintTests {

    /// Low process cap so pit armies saturate in a handful of cycles;
    /// maxCycles comfortably beyond the 5,000-cycle deathless threshold.
    private func hintConfig() -> BattleConfig {
        BattleConfig(coreSize: 800, maxCycles: 12_000, maxProcesses: 8,
                     maxLength: 100, minSeparation: 20)
    }

    /// The immortal churn engine: SPL forks in place, JMP loops. Saturates
    /// to the cap, never writes core, never dies.
    private let pitSource = """
        ;name Pit
                ORG p
        p       SPL $0, $0
                JMP $p
        """

    private func pitStandoffSession() -> BattleSession {
        let session = BattleSession()
        session.config = hintConfig()
        session.slots[0].source = pitSource
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = pitSource
        session.slots[1].pinnedAddress = 400
        // With no core writes, saturated pits eventually repeat state
        // exactly — the PROOF would fire and (correctly) supersede the
        // hint. Disable it to test the hint in isolation.
        session.detectStasis = false
        session.loadBattle()
        return session
    }

    private func step(_ session: BattleSession, untilCycle target: Int) {
        while (session.engine?.cycle ?? .max) < target, session.phase != .ended {
            session.stepOnce()
        }
    }

    @Test func hintFiresOnSaturatedDeathlessStandoff() {
        let session = pitStandoffSession()
        step(session, untilCycle: 4_990)
        #expect(session.showsStalemateHint == false)  // window not yet met
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        #expect(session.stasisInfo == nil)
        #expect(session.phase == .paused)  // advisory: the round runs on
        #expect(session.engine?.outcome == nil)
        #expect(session.deathlessCycles >= BattleSession.stalemateDeathlessCycles)
    }

    /// Unsaturated armies (imps: one process each) never trigger the hint,
    /// however long nothing dies — saturation is half the signature.
    @Test func hintRequiresSaturation() {
        let session = BattleSession()
        session.config = hintConfig()
        session.slots[0].source = Scenarios.impSource
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.detectStasis = false
        session.loadBattle()
        step(session, untilCycle: 5_100)
        #expect(session.showsStalemateHint == false)
        #expect(session.deathlessCycles >= BattleSession.stalemateDeathlessCycles)
    }

    @Test func hintNeedsTwoSurvivors() {
        let session = pitStandoffSession()
        session.removeWarrior(at: 1)  // solo pit: survivor finish, not a tie
        step(session, untilCycle: 5_100)
        #expect(session.engine?.aliveCount == 1)
        #expect(session.showsStalemateHint == false)
    }

    @Test func dismissalSilencesUntilReload() {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        session.stalemateHintDismissed = true
        #expect(session.showsStalemateHint == false)
        // Reload re-arms (fresh battle, fresh advisory).
        session.loadBattle()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
    }

    /// Poking a DAT onto one pit's loop cell restarts the killing: deaths
    /// resume, saturation wobbles, and the hint must withdraw — the battle
    /// is genuinely undecided again.
    @Test func resumedDeathsWithdrawTheHint() throws {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        // Overwrite warrior 1's JMP cell (address 401) with a DAT: every
        // process cycling through it dies while SPL keeps refilling.
        let bomb = try session.parseInstruction("DAT #0, #0").get()
        session.poke(address: 401, instruction: bomb)
        step(session, untilCycle: (session.engine?.cycle ?? 0) + 200)
        #expect(session.recorder.lastProcessDeathCycle != nil)
        #expect(session.showsStalemateHint == false)
    }

    // MARK: - Banner house rules (regressions from the adversarial review)

    /// The banner lesson applies here too: an advisory about how the round
    /// will end must never show over a round that HAS ended.
    @Test func hintNeverShowsOverEndedRound() {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        while session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.showsStalemateHint == false)
        session.roundEndAcknowledged = true  // "Explore the core"
        #expect(session.showsStalemateHint == false)
    }

    /// Accepting the hint must survive an interrupted dash: a pause-at-cycle
    /// (or watchpoint) stopping the run must not resurrect the hint the
    /// user just acted on — the stasis banner's old resurrection bug.
    @Test func acceptSurvivesAnInterruptedDash() {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        session.pauseAtCycle = 5_400
        session.acceptStalemateHint()
        #expect(session.stalemateHintDismissed == true)
        #expect(session.showsStalemateHint == false)
        session.pause()  // replace the async dash with deterministic steps
        while session.pauseAtCycle != nil, session.phase != .ended {
            session.stepOnce()
        }
        // Paused mid-dash, all heuristic conditions still met — and the
        // accepted hint stays gone.
        #expect(session.phase == .paused)
        #expect(session.showsStalemateHint == false)
    }

    /// The documented ⌘⏎ path is the menu's plain runToEnd() — it must
    /// retire the hint exactly like the banner's own button.
    @Test func menuRunToEndRetiresTheHint() {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        #expect(session.showsStalemateHint == true)
        session.runToEnd()
        #expect(session.stalemateHintDismissed == true)
        #expect(session.showsStalemateHint == false)
        session.pause()  // clean up the async run task
    }

    /// Time travel re-arms the dismissal (mirrors stasisAcknowledged): a
    /// poke branch discards the very future the dismissal was about.
    @Test func timeTravelReArmsDismissedHint() {
        let session = pitStandoffSession()
        step(session, untilCycle: 5_001)
        session.stalemateHintDismissed = true
        session.stepBack()
        #expect(session.stalemateHintDismissed == false)
        #expect(session.showsStalemateHint == false)  // below the tip: hidden
        session.stepOnce()  // back at the tip
        #expect(session.showsStalemateHint == true)
    }

    /// Match-round replays install through installBattle WITHOUT loadBattle:
    /// stasis state from the previous sandbox battle must not leak in — it
    /// would resurrect a stale proof banner and permanently suppress the
    /// hint (stasis detection never re-arms once stasisDone).
    @Test func replayedRoundResetsStaleStasis() async throws {
        let session = BattleSession()
        session.config = hintConfig()
        session.slots[0].source = Scenarios.impSource
        session.slots[0].pinnedAddress = 0
        session.slots[1].source = Scenarios.impSource
        session.slots[1].pinnedAddress = 400
        session.loadBattle()
        while session.stasisInfo == nil, session.phase != .ended {
            session.stepOnce()
        }
        #expect(session.stasisInfo != nil)  // the proof fired in the sandbox
        session.matchRounds = 2
        let match = try await finishedMatch(session)
        session.replayRound(match.results[0])
        #expect(session.phase == .loaded)
        #expect(session.stasisInfo == nil)  // fresh battle, fresh detection
        #expect(session.showsStasisBanner == false)
    }

    // MARK: - Recorder death tracking

    @Test func recorderTracksProcessDeathsAndTruncation() {
        let session = BattleSession()
        session.config = BattleConfig(coreSize: 800, maxCycles: 8000, maxProcesses: 800,
                                      maxLength: 100, minSeparation: 20)
        session.loadBattle()  // Dwarf vs Imp: Dwarf eventually kills the imp
        while session.postMortem == nil, session.phase != .ended {
            session.stepOnce()
        }
        let deathCycle = session.recorder.lastProcessDeathCycle
        #expect(deathCycle != nil)
        #expect(deathCycle == session.postMortem?.cycle)
        // Truncating to before the death forgets it.
        let fatalStep = session.postMortem!.fatalStep
        session.recorder.truncate(to: fatalStep)
        #expect(session.recorder.lastProcessDeathCycle == nil)
    }
}
