import Testing
import Foundation
import SwiftUI  // Path, for the ring-footprint geometry tests
@testable import CoreWarUI
@testable import CoreWarKit

private func quickConfig(maxCycles: Int = 30) -> BattleConfig {
    BattleConfig(coreSize: 800, maxCycles: maxCycles, maxProcesses: 800,
                 maxLength: 100, minSeparation: 20)
}

@MainActor
@Suite struct BattleSessionTests {
    private func freshSession(maxCycles: Int = 30) -> BattleSession {
        let session = BattleSession()
        session.config = quickConfig(maxCycles: maxCycles)
        return session
    }

    @Test func loadReachesLoadedPhaseWithPlacements() {
        let session = freshSession()
        session.loadBattle()
        #expect(session.phase == .loaded)
        #expect(session.engine != nil)
        #expect(session.slots[0].loadAddress != nil)
        #expect(session.slots[1].loadAddress != nil)
        #expect(session.warriorNames == ["Dwarf", "Imp"])
        #expect(session.render.coreSize == 800)
        #expect(session.loadError == nil)
    }

    @Test func stepOncePausesAndRecords() {
        let session = freshSession()
        session.loadBattle()
        session.stepOnce()
        #expect(session.phase == .paused)
        #expect(session.totalSteps == 1)
        #expect(session.lastRecord?.warrior == 0)
        #expect(session.lastRecord?.cycle == 0)
    }

    @Test func stepCycleAdvancesOneFullPass() {
        let session = freshSession()
        session.loadBattle()
        session.stepCycle()
        #expect(session.engine?.cycle == 1)
        #expect(session.totalSteps == 2)  // one instruction per living warrior
    }

    @Test func runsToTieAtCycleLimit() {
        let session = freshSession(maxCycles: 25)
        // Two imps can never kill each other → guaranteed cycle-limit tie.
        session.slots[0].source = Scenarios.impSource
        session.slots[1].source = Scenarios.impSource
        session.loadBattle()
        while session.phase != .ended {
            session.stepOnce()
        }
        let outcome = session.engine?.outcome
        #expect(outcome?.reason == .cycleLimit)
        #expect(outcome?.survivors == [0, 1])
        #expect(session.totalSteps == 50)
    }

    @Test func assemblyErrorsBlockLoading() {
        let session = freshSession()
        session.slots[0].source = "FROB 1, 2"
        session.loadBattle()
        #expect(session.phase == .setup)
        #expect(session.engine == nil)
        #expect(session.loadError != nil)
        #expect(!session.slots[0].diagnostics.isEmpty)
        #expect(session.slots[1].diagnostics.isEmpty)
    }

    @Test func sameSeedReproducesPlacements() {
        let a = freshSession()
        a.seed = 777
        a.loadBattle()
        let b = freshSession()
        b.seed = 777
        b.loadBattle()
        #expect(a.slots.map(\.loadAddress) == b.slots.map(\.loadAddress))
        #expect(a.engine == b.engine)
    }

    @Test func editedBadgeTracksBufferChanges() {
        let session = freshSession()
        session.loadBattle()
        #expect(!session.slots[0].isEdited)
        session.slots[0].source += "\n; tweak"
        #expect(session.slots[0].isEdited)
        session.loadBattle()
        #expect(!session.slots[0].isEdited)
    }

    @Test func speedLabels() {
        #expect(BattleSession.speedLabel(0) == "1")
        #expect(BattleSession.speedLabel(3) == "60")
        #expect(BattleSession.speedLabel(5) == "1k")
        #expect(BattleSession.speedLabel(BattleSession.speedDetents.count - 1) == "Max")
    }
}

@MainActor
@Suite struct RenderModelTests {
    @Test func resetMarksLoadedCodeAsOwned() throws {
        let config = quickConfig()
        let warriors = [
            try Assembler.assembleOrThrow(Scenarios.dwarfSource, config: config),
            try Assembler.assembleOrThrow(Scenarios.impSource, config: config),
        ]
        let loaded = try Loader.place(warriors, config: config, addresses: [0, 400])
        let render = RenderModel()
        render.reset(config: config, warriors: loaded, at: 100.0)
        #expect(render.owner[0] == 0)
        #expect(render.owner[3] == 0)
        #expect(render.owner[4] == -1)
        #expect(render.owner[400] == 1)
        #expect(render.generation == 1)
    }

    @Test func applyFoldsWriteReadAndDeathEvents() {
        let render = RenderModel()
        render.reset(config: quickConfig(), warriors: [], at: 100.0)
        let record = StepRecord(
            cycle: 0, warrior: 1, pc: 5, instruction: .background,
            events: [
                .coreWrite(address: 9, before: .background, after: .background, cause: .moveDest),
                .coreRead(address: 11),
                .processDied(warrior: 1, pc: 5, cause: .executedDAT),
            ])
        render.apply([record], at: 101.0)
        #expect(render.owner[9] == 1)
        #expect(render.lastWrite[9] == 101.0)
        #expect(render.readOwner[11] == 1)
        #expect(render.execOwner[5] == 1)
        #expect(render.lastDeath[5] == 101.0)
    }
}

@Suite struct DecodeLineTests {
    @Test func formatsResolutionChainAndAction() throws {
        var config = BattleConfig.standard
        config.maxCycles = 100
        let dwarf = try Assembler.assembleOrThrow(Scenarios.dwarfSource, config: config)
        let loaded = try Loader.place([dwarf], config: config, addresses: [0])
        var engine = Engine(config: config, warriors: loaded)
        _ = engine.step()                            // ADD.AB #4, $3
        let mov = engine.step()!                     // MOV.I $2, @2 → bombs cell 7
        let line = DecodeLine.format(mov, names: ["Dwarf"], coreSize: config.coreSize)
        #expect(line.contains("W1 Dwarf"))
        #expect(line.contains("1: MOV.I $2, @2"))
        #expect(line.contains("A:$2→3"))
        #expect(line.contains("B:@2→[3]→7"))
        #expect(line.contains("wrote 7"))
        #expect(line.contains("▸ queued 2"))
    }

    @Test func formatsDeathAndElimination() throws {
        let config = BattleConfig(coreSize: 800, maxCycles: 100)
        let dat = try Assembler.assembleOrThrow("DAT #0, #0", config: config)
        let loaded = try Loader.place([dat], config: config, addresses: [0])
        var engine = Engine(config: config, warriors: loaded)
        let record = engine.step()!
        let line = DecodeLine.format(record, names: ["Doomed"], coreSize: 800)
        #expect(line.contains("process died (DAT)"))
        #expect(line.contains("W1 eliminated"))
        #expect(line.contains("▸ —"))
    }

    @Test func tickerAggregates() {
        let line = DecodeLine.ticker(
            cycle: 14_200, names: ["Dwarf", "Imp"],
            processCounts: [2_041, 1], rate: 3_100_000)
        #expect(line.contains("c14,200"))
        #expect(line.contains("Dwarf 2,041 procs"))
        #expect(line.contains("Imp 1 proc"))
        #expect(line.contains("3.1M ips"))
    }

    @Test func signedDisplay() {
        #expect(DecodeLine.signed(7_998, 8_000) == -2)
        #expect(DecodeLine.signed(2, 8_000) == 2)
        #expect(DecodeLine.signed(4_000, 8_000) == 4_000)
    }
}

@Suite struct GridGeometryTests {
    @Test func columnsAreMultiplesOfTenCoveringRoot() {
        #expect(GridGeometry.columns(for: 8_000) == 90)
        #expect(GridGeometry.columns(for: 800) == 30)
        #expect(GridGeometry.columns(for: 80) == 10)
        #expect(GridGeometry.columns(for: 55_440) == 240)
        #expect(GridGeometry.columns(for: 1) == 10)
    }

    /// Int() truncates toward zero: clicks in the letterbox margin up to a
    /// full cell left/above the origin used to pin edge cells.
    @Test func letterboxClicksDoNotHitEdgeCells() {
        // 80 cells in a wide pane: 10×8 grid letterboxed horizontally.
        let geometry = GridGeometry(coreSize: 80, size: CGSize(width: 1000, height: 400))
        #expect(geometry.originX > 1)  // the letterbox actually exists
        #expect(geometry.index(at: CGPoint(x: geometry.originX - 1, y: geometry.originY + 1)) == nil)
        #expect(geometry.index(at: CGPoint(x: geometry.originX + 1, y: geometry.originY - 1)) == nil)
        #expect(geometry.index(at: CGPoint(x: geometry.originX + 1, y: geometry.originY + 1)) == 0)
    }
}

@Suite struct RingGeometryTests {
    private let size = CGSize(width: 600, height: 500)

    @Test func centersLieOnTheCircle() {
        for m in [80, 800, 8_000] {
            let ring = RingGeometry(coreSize: m, size: size)
            for index in 0..<m {
                let c = ring.center(index)
                let distance = ((c.x - ring.hub.x) * (c.x - ring.hub.x)
                    + (c.y - ring.hub.y) * (c.y - ring.hub.y)).squareRoot()
                #expect(abs(distance - ring.radius) < 0.001)
            }
        }
    }

    @Test func addressZeroAtTwelveOClockRunningClockwise() {
        let ring = RingGeometry(coreSize: 80, size: size)
        let top = ring.center(0)
        #expect(abs(top.x - ring.hub.x) < 0.001)
        #expect(abs(top.y - (ring.hub.y - ring.radius)) < 0.001)
        // A quarter of the way around = 3 o'clock ⇒ clockwise.
        let quarter = ring.center(20)
        #expect(abs(quarter.x - (ring.hub.x + ring.radius)) < 0.001)
        #expect(abs(quarter.y - ring.hub.y) < 0.001)
    }

    /// The closure is literal: M−1 and 0 are as adjacent as any neighbors.
    @Test func neighborSpacingIsConstantIncludingTheWrap() {
        let m = 80
        let ring = RingGeometry(coreSize: m, size: size)
        func gap(_ a: Int, _ b: Int) -> CGFloat {
            let p = ring.center(a), q = ring.center(b)
            return ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)).squareRoot()
        }
        let expected = 2 * ring.radius * sin(.pi / CGFloat(m))
        for index in 0..<(m - 1) {
            #expect(abs(gap(index, index + 1) - expected) < 0.001)
        }
        #expect(abs(gap(m - 1, 0) - expected) < 0.001)
    }

    /// Would fail without the +0.5 half-cell offset in the hit-test.
    @Test func indexCenterRoundTrips() {
        for m in [80, 800, 8_000] {
            let ring = RingGeometry(coreSize: m, size: size)
            for index in 0..<m {
                #expect(ring.index(at: ring.center(index)) == index)
            }
        }
    }

    @Test func outOfBandPointsReturnNil() {
        let ring = RingGeometry(coreSize: 80, size: size)
        #expect(ring.index(at: ring.hub) == nil)
        #expect(ring.index(at: CGPoint(x: 1, y: 1)) == nil)  // corner
        let inner = CGPoint(x: ring.hub.x, y: ring.hub.y - ring.radius + 2.5 * ring.cell)
        let outer = CGPoint(x: ring.hub.x, y: ring.hub.y - ring.radius - 2.5 * ring.cell)
        #expect(ring.index(at: inner) == nil)
        #expect(ring.index(at: outer) == nil)
    }

    /// Tiny's ~2pt arcs go sub-legible: cells render as radial stripes of
    /// a thick annulus, and every footprint-derived visual (outline boxes,
    /// markers) sizes to the stripe, not the invisible arc.
    @Test func subLegibleRingRendersRadialStripes() {
        let tiny = RingGeometry(coreSize: 800, size: CGSize(width: 600, height: 500))
        #expect(tiny.cell < RingGeometry.beadLegibilityFloor)
        #expect(tiny.radialThickness >= 12)
        #expect(tiny.rect(0, gap: 0).width == tiny.radialThickness)
        #expect(tiny.markerScale == tiny.radialThickness)
        // The stripe is a real quad straddling the circle radially.
        var stripe = Path()
        tiny.addCellFootprint(0, gap: 0, to: &stripe)
        let bounds = stripe.boundingRect
        #expect(bounds.height >= tiny.radialThickness - 0.5)  // radial at 12 o'clock
        #expect(bounds.contains(tiny.center(0)))

        // Nano stays beads: legible cells keep square footprints.
        let nano = RingGeometry(coreSize: 80, size: CGSize(width: 600, height: 500))
        #expect(nano.cell >= RingGeometry.beadLegibilityFloor)
        #expect(nano.radialThickness == nano.cell)
        #expect(nano.markerScale == nano.cell)
        #expect(nano.rect(0, gap: 0).width == nano.cell)
    }

    /// The cap shrinks the RADIUS, not the spacing: beads always touch.
    @Test func capDerivesRadiusSoBeadsStillTouch() {
        let ring = RingGeometry(coreSize: 80, size: CGSize(width: 4000, height: 4000))
        #expect(ring.cell == RingGeometry.maxCell)
        let expectedRadius = RingGeometry.maxCell * 80 / (2 * .pi)
        #expect(abs(ring.radius - expectedRadius) < 0.001)
    }
}

@MainActor
@Suite struct RingViewGatingTests {
    /// The ring is available on every core size (the radial-stripe mode
    /// removed the legibility gate) and the preference survives preset
    /// switches — including the 8000-cell Standard core.
    @Test func ringWorksOnEveryPreset() {
        let session = BattleSession()
        session.config = .tiny
        session.loadBattle()
        session.ringViewPreferred = true
        session.applyPreset(.standard)
        #expect(session.ringViewPreferred == true)
        // Standard's ring is deep in stripe mode: sub-point arcs, floored
        // stripe thickness and markers.
        let ring = RingGeometry(coreSize: 8_000, size: CGSize(width: 600, height: 500))
        #expect(ring.cell < 1)
        #expect(ring.radialThickness >= 12)
        #expect(ring.markerScale == ring.radialThickness)
        session.applyPreset(.nano)
        #expect(session.ringViewPreferred == true)
    }
}
