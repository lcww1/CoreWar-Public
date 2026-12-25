/// The core view per ui-spec §3, M3 edition: L0 color encoding with decay,
/// process markers, watchpoint brackets, source/destination resolution lines
/// while stepping, and cell hit-testing (click pins the inspector; while
/// paused, double-click pins and jumps to the poke editor).

import SwiftUI
import CoreWarKit

struct GridGeometry {
    let count: Int
    let columns: Int
    let rows: Int
    let cell: CGFloat
    let originX: CGFloat
    let originY: CGFloat

    /// Grid width: smallest multiple of 10 ≥ √M (ui-spec §3.1). Pure math —
    /// lives here (nonisolated), not on the main-actor View.
    static func columns(for coreSize: Int) -> Int {
        let root = Int(Double(coreSize).squareRoot().rounded(.up))
        return max(10, ((root + 9) / 10) * 10)
    }

    init(coreSize: Int, size: CGSize) {
        count = coreSize
        columns = Self.columns(for: max(1, coreSize))
        rows = max(1, (max(1, coreSize) + columns - 1) / columns)
        cell = min(size.width / CGFloat(columns), size.height / CGFloat(rows))
        originX = (size.width - cell * CGFloat(columns)) / 2
        originY = (size.height - cell * CGFloat(rows)) / 2
    }

    func rect(_ index: Int, gap: CGFloat = 0) -> CGRect {
        CGRect(
            x: originX + CGFloat(index % columns) * cell + gap / 2,
            y: originY + CGFloat(index / columns) * cell + gap / 2,
            width: cell - gap, height: cell - gap)
    }

    func center(_ index: Int) -> CGPoint {
        let r = rect(index)
        return CGPoint(x: r.midX, y: r.midY)
    }

    func index(at point: CGPoint) -> Int? {
        guard cell > 0 else { return nil }
        // Int() truncates toward zero: without this guard, a point up to one
        // full cell left/above the origin lands in column/row 0, so clicks
        // in the letterbox margin pinned edge cells.
        guard point.x >= originX, point.y >= originY else { return nil }
        let column = Int((point.x - originX) / cell)
        let row = Int((point.y - originY) / cell)
        guard column >= 0, column < columns, row >= 0, row < rows else { return nil }
        let index = row * columns + column
        return index < count ? index : nil
    }
}

/// The layout seam (ui-spec §3.1): maps core addresses to view-space cells.
/// Zoom-readiness contract for the future interactive-zoom round:
///  1. Geometries are constructed ONLY at the two funnels in CoreGridView
///     (the draw entry and hitTest) — nothing else may build one.
///  2. Every member operates in final view space; consumers never see
///     layout internals.
///  3. Zoom threads (scale, offset) through both inits at the funnels —
///     hit-testing composes automatically, and the semantic-zoom
///     thresholds react because `cell` scales with the transform. (Never
///     zoom via a GraphicsContext transform: that would leave `cell` in
///     layout space and freeze the L0/L1/L2 thresholds.)
protocol CoreGeometry {
    var count: Int { get }
    /// Characteristic cell footprint in points — every visual constant
    /// (fonts, pulse radii, line widths, gap, semantic-zoom thresholds)
    /// scales from this. Grid: square side. Ring: arc length per bead.
    var cell: CGFloat { get }
    /// Faint placeholders for unowned cells: the ring must read as a closed
    /// circle before ownership spreads, and the grid's faint field makes
    /// the core's extent — including the ragged final row, where 7999
    /// wraps to 0 — subtly apparent against the letterbox.
    var showsEmptyCells: Bool { get }
    func rect(_ index: Int, gap: CGFloat) -> CGRect
    func center(_ index: Int) -> CGPoint
    func index(at point: CGPoint) -> Int?
    /// Add cell `index`'s fill footprint to `path`. Declared as a
    /// requirement (not extension-only) so generic call sites dispatch to
    /// the ring's radial-stripe override; the default is the plain rect.
    func addCellFootprint(_ index: Int, gap: CGFloat, to path: inout Path)
    /// Scalar for decorative markers (locate pulses, resolution endpoint
    /// rings). Defaults to `cell`; the ring floors it so markers stay
    /// visible when arcs go sub-legible.
    var markerScale: CGFloat { get }
}

extension CoreGeometry {
    func addCellFootprint(_ index: Int, gap: CGFloat, to path: inout Path) {
        path.addRect(rect(index, gap: gap))
    }
    var markerScale: CGFloat { cell }
}

extension GridGeometry: CoreGeometry {
    var showsEmptyCells: Bool { true }
}

/// The core as the closed ring it really is (ui-spec §3.1's deferred
/// novelty): M beads on one circle, address 0 at 12 o'clock, addresses
/// running clockwise (screen-flipped y makes the plain angle formula
/// clockwise with no negation). Capping `cell` and DERIVING the radius
/// keeps beads exactly touching at any pane size. The 40pt cap also keeps
/// `cell` < 48, so the L2 text and corner-parking branches are provably
/// unreachable here — the ring trades text density for topology; the
/// future zoom round recovers the text.
struct RingGeometry: CoreGeometry {
    let count: Int
    /// Arc length per bead.
    let cell: CGFloat
    /// View center (named to avoid clashing with center(_:)).
    let hub: CGPoint
    /// Radius of the bead-center circle.
    let radius: CGFloat

    static let fillFactor: CGFloat = 0.82
    static let maxCell: CGFloat = 40
    /// Below this arc length, beads are sub-legible (Tiny: ~2pt) and cells
    /// render as radial stripes of a thick annulus instead — the arc
    /// direction is spacing-constrained, the radial direction is free.
    static let beadLegibilityFloor: CGFloat = 8

    var showsEmptyCells: Bool { true }

    /// Radial depth of a cell's stripe when arcs go sub-legible.
    var radialThickness: CGFloat {
        cell >= Self.beadLegibilityFloor ? cell : min(max(cell * 6, 12), 28)
    }

    var markerScale: CGFloat { max(cell, radialThickness) }

    init(coreSize: Int, size: CGSize) {
        count = max(1, coreSize)
        let fit = min(size.width, size.height) / 2 * Self.fillFactor
        cell = min(2 * .pi * fit / CGFloat(count), Self.maxCell)
        radius = cell * CGFloat(count) / (2 * .pi)
        hub = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    private func angle(_ index: Int) -> CGFloat {
        -.pi / 2 + 2 * .pi * CGFloat(index) / CGFloat(count)
    }

    func center(_ index: Int) -> CGPoint {
        let a = angle(index)
        return CGPoint(x: hub.x + radius * cos(a), y: hub.y + radius * sin(a))
    }

    func rect(_ index: Int, gap: CGFloat) -> CGRect {
        let c = center(index)
        // Sub-legible mode: the visible footprint is the radial stripe, so
        // outlines, brackets, and process dots size to its thickness — a
        // 2pt box around a 12pt stripe would vanish.
        let side = cell >= Self.beadLegibilityFloor ? cell - gap : radialThickness
        return CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side)
    }

    func addCellFootprint(_ index: Int, gap: CGFloat, to path: inout Path) {
        guard cell < Self.beadLegibilityFloor else {
            path.addRect(rect(index, gap: gap))
            return
        }
        // Annular-sector stripe, approximated by its corner quad: at the
        // ≤2° per cell where this mode runs, the chord-vs-arc difference
        // is sub-pixel — and explicit points sidestep addArc's flipped-y
        // clockwise pitfalls entirely.
        let half = .pi / CGFloat(count)
        let mid = angle(index)
        let inner = radius - radialThickness / 2
        let outer = radius + radialThickness / 2
        func point(_ r: CGFloat, _ a: CGFloat) -> CGPoint {
            CGPoint(x: hub.x + r * cos(a), y: hub.y + r * sin(a))
        }
        path.move(to: point(inner, mid - half))
        path.addLine(to: point(outer, mid - half))
        path.addLine(to: point(outer, mid + half))
        path.addLine(to: point(inner, mid + half))
        path.closeSubpath()
    }

    func index(at point: CGPoint) -> Int? {
        guard cell > 0 else { return nil }
        let dx = point.x - hub.x
        let dy = point.y - hub.y
        let distance = (dx * dx + dy * dy).squareRoot()
        // Radial band with a floor: Tiny's ~1.6pt beads would otherwise
        // leave a ±1.2pt click target.
        guard abs(distance - radius) <= max(cell * 0.75, 8) else { return nil }
        var theta = atan2(dy, dx) + .pi / 2  // 0 at 12 o'clock
        if theta < 0 { theta += 2 * .pi }
        // +0.5: beads are CENTERED on their angles — without it, a click on
        // the counterclockwise half of bead 0 lands on bead M−1. The
        // normalization above also makes truncation safe, and % count
        // absorbs the θ ≈ 2π boundary.
        return Int((theta / (2 * .pi)) * CGFloat(count) + 0.5) % count
    }
}

public struct CoreGridView: View {
    private let session: BattleSession
    private let interactive: Bool
    @FocusState private var focused: Bool
    @State private var fadeTime = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate

    public init(session: BattleSession, interactive: Bool = true) {
        self.session = session
        self.interactive = interactive
    }

    static func fadeFrames(since change: Double) -> [Date] {
        (0...37).map { Date(timeIntervalSinceReferenceDate: change + Double($0) / 30) }
    }

    // On macOS 27 an exhausted explicit TimelineView can keep scheduling
    // layout indefinitely. Drive only the remaining frames, then leave a
    // static Canvas. A new step, playback or window closure cancels the task.
    private func fade(since change: Double) async {
        let start = max(change, Date.timeIntervalSinceReferenceDate)
        let origin = ContinuousClock.now
        fadeTime = start
        for frame in Self.fadeFrames(since: change) {
            let time = frame.timeIntervalSinceReferenceDate
            guard time > start else { continue }
            let deadline = origin.advanced(by: .seconds(time - start))
            do {
                try await Task.sleep(until: deadline, clock: .continuous)
            } catch { return }
            fadeTime = time
        }
    }

    private func board(at time: Double) -> some View {
        Canvas { context, size in
            draw(in: &context, size: size, now: time)
        }
    }

    public var body: some View {
        let lastChange = session.render.activity.lastChange
        let running = session.isRunning
        GeometryReader { proxy in
            Group {
                if reduceMotion {
                    board(at: lastChange + 2)
                } else if running {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                        board(at: timeline.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    board(at: max(lastChange, fadeTime))
                        .task(id: lastChange) { await fade(since: lastChange) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { location in
                if let index = hitTest(location, size: proxy.size) {
                    session.pinnedCell = index
                    session.inspectorTab = .cell
                }
                focused = true
            }
            .onTapGesture { location in
                if let index = hitTest(location, size: proxy.size) {
                    session.pinnedCell = index
                    session.inspectorTab = .cell
                }
                focused = true
            }
        }
        .background(Palette.coreBackground)
        .allowsHitTesting(interactive)
        .focusable(interactive, interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused { Rectangle().strokeBorder(Color.accentColor, lineWidth: 3).allowsHitTesting(false) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(session.ringViewPreferred ? "Battle core, ring" : "Battle core, grid")
        .accessibilityValue(session.coreSummary)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.requestCellAddress() }
        .accessibilityHint("Activate to inspect a cell. Space runs or pauses. Left and right arrows step.")
        .accessibilityAction(named: "Run or pause") { session.toggleRun() }
        .accessibilityAction(named: "Step forward") { session.stepOnce() }
        .accessibilityAction(named: "Step back") { session.stepBack() }
        .accessibilityHidden(!interactive)
        .onKeyPress(.return) { session.requestCellAddress(); return .handled }
        .onKeyPress(.space) { session.toggleRun(); return .handled }
        .onKeyPress(KeyEquivalent(".")) { session.stepOnce(); return .handled }
        .onKeyPress(KeyEquivalent(">")) { session.stepCycle(); return .handled }
        .onKeyPress(KeyEquivalent(",")) { session.stepBack(); return .handled }
        .onKeyPress(.leftArrow) { session.stepBack(); return .handled }
        .onKeyPress(.rightArrow) { session.stepOnce(); return .handled }
        .onKeyPress(KeyEquivalent("[")) {
            session.speedIndex = max(0, session.speedIndex - 1)
            return .handled
        }
        .onKeyPress(KeyEquivalent("]")) {
            session.speedIndex = min(BattleSession.speedDetents.count - 1, session.speedIndex + 1)
            return .handled
        }
        .onAppear { focused = interactive && !session.addressFocusRequested }
        .onChange(of: session.playbackFocusRequest) {
            if interactive && session.playbackFocusRequest == .core {
                session.playbackFocusRequest = nil
                focused = true
            }
        }
    }

    /// Hit-test funnel (geometry construction site 1 of 2 — see the
    /// CoreGeometry zoom contract). Serves both tap gestures.
    private func hitTest(_ location: CGPoint, size: CGSize) -> Int? {
        let m = session.render.coreSize
        guard m > 0 else { return nil }
        return session.ringViewPreferred
            ? RingGeometry(coreSize: m, size: size).index(at: location)
            : GridGeometry(coreSize: m, size: size).index(at: location)
    }

    /// Draw entry (geometry construction site 2 of 2): branch once per
    /// frame, then everything downstream is generic — static dispatch in
    /// the per-cell loops.
    private func draw(in context: inout GraphicsContext, size: CGSize, now: Double) {
        let m = session.render.coreSize
        guard m > 0 else {
            let text = Text("Load a battle to see the core")
                .font(.title3)
                .foregroundStyle(.white)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
            return
        }
        if session.ringViewPreferred {
            draw(in: &context, size: size, now: now,
                 geometry: RingGeometry(coreSize: m, size: size))
        } else {
            draw(in: &context, size: size, now: now,
                 geometry: GridGeometry(coreSize: m, size: size))
        }
    }

    private func draw<G: CoreGeometry>(
        in context: inout GraphicsContext, size: CGSize, now: Double, geometry: G
    ) {
        let render = session.render
        let m = render.coreSize
        let gap: CGFloat = geometry.cell >= 4 ? max(0.5, geometry.cell * 0.10) : 0

        // --- Empty cells ----------------------------------------------------
        // Unowned cells get a faint field: the ring reads as a closed
        // circle before ownership spreads, and the grid's core boundary —
        // including the ragged final row — becomes subtly apparent.
        if geometry.showsEmptyCells {
            var empty = Path()
            for index in 0..<m where render.owner[index] == -1 {
                geometry.addCellFootprint(index, gap: gap, to: &empty)
            }
            context.fill(empty, with: .color(.white.opacity(0.05)))
        }

        var edits = Path()
        for index in 0..<m where render.owner[index] == RenderModel.userEdit {
            geometry.addCellFootprint(index, gap: gap, to: &edits)
        }
        context.fill(edits, with: .color(.white.opacity(0.75)))

        // --- Owned cells, batched by (owner, intensity bucket) -------------
        var ownedPaths: [Int: Path] = [:]
        for index in 0..<m {
            let owner = render.owner[index]
            guard owner >= 0 else { continue }
            let age = now - render.lastWrite[index]
            let decay = reduceMotion ? 0 : min(1.0, max(0.0, 1.0 - age))
            let bucket = min(8, Int(decay * 8.0))
            geometry.addCellFootprint(
                index, gap: gap, to: &ownedPaths[Int(owner) * 16 + bucket, default: Path()])
        }
        for (key, path) in ownedPaths {
            let base = contrast == .increased ? 0.95 : 0.55
            let intensity = base + (1 - base) * (Double(key % 16) / 8.0)
            context.fill(path, with: .color(Palette.warrior(key / 16).opacity(intensity)))
        }

        // On small grid cells use a different footprint for each writer.
        // Sub-pixel ring stripes are identified through the counts and inspector.
        if differentiate && (geometry.cell >= 8 || geometry is GridGeometry) {
            var cuts = Path()
            for index in 0..<m where render.owner[index] >= 0 {
                let owner = Int(render.owner[index])
                let rect = geometry.rect(index, gap: gap)
                let d = min(rect.width * 0.48, 6)
                // Leave the mnemonic and values unobstructed at Nano scale.
                let x = rect.midX - d / 2
                let y = geometry.cell >= 48 ? rect.maxY - d - 1 : rect.midY - d / 2
                // Three independent notches encode W2–W8. W1 stays solid.
                if owner & 1 != 0 {
                    cuts.addRect(CGRect(x: x, y: y, width: d, height: d))
                }
                if owner & 2 != 0 {
                    cuts.addRect(CGRect(x: rect.minX, y: y, width: d / 2, height: d))
                }
                if owner & 4 != 0 {
                    cuts.addRect(CGRect(x: x, y: rect.minY, width: d, height: d / 2))
                }
            }
            context.fill(cuts, with: .color(.black))
        }

        // --- Read pulses ----------------------------------------------------
        for index in 0..<m {
            let readAge = now - render.lastRead[index]
            if readAge < 0.4, render.readOwner[index] >= 0 {
                let alpha = 0.5 * (1.0 - readAge / 0.4)
                var outline = Path()
                geometry.addCellFootprint(index, gap: gap, to: &outline)
                context.stroke(
                    outline,
                    with: .color(Palette.warrior(Int(render.readOwner[index])).opacity(alpha)),
                    lineWidth: max(0.5, geometry.cell * 0.12))
            }
        }

        // --- Execution dots -------------------------------------------------
        for index in 0..<m {
            let execAge = now - render.lastExec[index]
            if execAge < 0.6 {
                let alpha = 1.0 - execAge / 0.6
                let base = geometry.rect(index, gap: gap)
                context.fill(
                    Path(ellipseIn: base.insetBy(dx: base.width * 0.28, dy: base.height * 0.28)),
                    with: .color(.white.opacity(alpha * 0.9)))
            }
        }

        // --- Death flashes --------------------------------------------------
        for index in 0..<m {
            let deathAge = now - render.lastDeath[index]
            if deathAge < 0.5 {
                var flash = Path()
                geometry.addCellFootprint(index, gap: gap, to: &flash)
                context.fill(
                    flash,
                    with: .color(Palette.deathFlash.opacity(0.7 * (1.0 - deathAge / 0.5))))
            }
        }

        // --- Semantic zoom (ui-spec §3.1): glyphs at L1, mnemonics at L2 ---
        // Text resolution is the expensive step (it stalled Tiny battles once
        // ownership spread to hundreds of cells): resolve each distinct
        // string ONCE per frame and stamp the resolved text per cell.
        if let engine = session.engine {
            if geometry.cell >= 48 {
                // L2: full mnemonic in every cell (nano-scale cores).
                var lineCache: [String: GraphicsContext.ResolvedText] = [:]
                var valueCache: [String: GraphicsContext.ResolvedText] = [:]
                for index in 0..<m {
                    let instruction = engine.core[index]
                    let dim = render.owner[index] == -1
                    let center = geometry.center(index)
                    if !dim {
                        let panel = geometry.rect(index, gap: gap).insetBy(dx: 2, dy: geometry.cell * 0.22)
                        context.fill(Path(roundedRect: panel, cornerRadius: 3), with: .color(.black.opacity(0.84)))
                    }
                    let lineKey = "\(instruction.opcode.mnemonic).\(instruction.modifier.token)|\(dim)"
                    let line = lineCache[lineKey] ?? {
                        let resolved = context.resolve(
                            Text("\(instruction.opcode.mnemonic).\(instruction.modifier.token)")
                                .font(.system(size: geometry.cell * 0.20, design: .monospaced))
                                .foregroundStyle(.white.opacity(dim ? (contrast == .increased ? 0.85 : 0.62) : 1)))
                        lineCache[lineKey] = resolved
                        return resolved
                    }()
                    context.draw(line, at: CGPoint(x: center.x, y: center.y - geometry.cell * 0.13))
                    let valueText = "\(DecodeLine.signed(instruction.aValue, m)),\(DecodeLine.signed(instruction.bValue, m))"
                    let valueKey = "\(valueText)|\(dim)"
                    let values = valueCache[valueKey] ?? {
                        let resolved = context.resolve(
                            Text(valueText)
                                .font(.system(size: geometry.cell * 0.14, design: .monospaced))
                                .foregroundStyle(.white.opacity(dim ? (contrast == .increased ? 0.85 : 0.62) : 1)))
                        valueCache[valueKey] = resolved
                        return resolved
                    }()
                    context.draw(values, at: CGPoint(x: center.x, y: center.y + geometry.cell * 0.13))
                }
            } else if geometry.cell >= 16 {
                // L1: opcode-class glyphs on owned cells — 8 resolves max.
                var glyphCache: [String: GraphicsContext.ResolvedText] = [:]
                for index in 0..<m where render.owner[index] != -1 {
                    let glyph = Self.glyph(for: engine.core[index].opcode)
                    context.fill(Path(ellipseIn: geometry.rect(index, gap: geometry.cell * 0.24)),
                                 with: .color(.black.opacity(0.85)))
                    let resolved = glyphCache[glyph] ?? {
                        let text = context.resolve(
                            Text(glyph)
                                .font(.system(size: geometry.cell * 0.5))
                                .foregroundStyle(.white))
                        glyphCache[glyph] = text
                        return text
                    }()
                    context.draw(resolved, at: geometry.center(index))
                }
            }
        }

        // --- Watchpoint brackets -------------------------------------------
        // Dashed yellow, deliberately distinct from the solid white pinned
        // outline. Armed tripwires bright; monitor-only watchpoints dim.
        for address in session.watchedCells where address < m {
            let armed = session.isWatchPausing(address)
            context.stroke(
                Path(geometry.rect(address, gap: 0).insetBy(dx: -1.5, dy: -1.5)),
                with: .color(.yellow.opacity(armed ? 0.95 : 0.4)),
                style: StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
        }

        // --- Editor-caret glow ---------------------------------------------
        // The cell the source cursor maps to: warrior-colored and gently
        // breathing, distinct from the dashed-yellow watch brackets and
        // drawn under the pinned outline so pinning stays dominant. The
        // glow settles along with the rest of the paused board.
        if let glow = session.cursorGlowAddress, glow < m {
            let breathe = reduceMotion || !session.isRunning ? 1 : 0.6 + 0.4 * sin(now * 2 * .pi / 1.6)
            let color = Palette.warrior(session.selectedWarrior)
            context.stroke(
                Path(geometry.rect(glow, gap: 0).insetBy(dx: -2.5, dy: -2.5)),
                with: .color(color.opacity(0.35 * breathe)),
                lineWidth: 3)
            context.stroke(
                Path(geometry.rect(glow, gap: 0).insetBy(dx: -1, dy: -1)),
                with: .color(color.opacity(0.85)),
                lineWidth: 1.2)
        }

        // --- Pinned cell ----------------------------------------------------
        if let pinned = session.pinnedCell, (0..<m).contains(pinned) {
            context.stroke(
                Path(geometry.rect(pinned, gap: 0).insetBy(dx: -1.5, dy: -1.5)),
                with: .color(.white),
                lineWidth: contrast == .increased ? 3 : 2)
        }

        // --- Locate pulses: expanding rings at a warrior's processes -------
        for pulse in render.pulses where !reduceMotion {
            let age = now - pulse.at
            guard age >= 0, age < 1.2, pulse.address < m else { continue }
            let progress = age / 1.2
            let center = geometry.center(pulse.address)
            let radius = geometry.markerScale * (0.7 + 2.5 * progress)
            context.stroke(
                Path(ellipseIn: CGRect(
                    x: center.x - radius, y: center.y - radius,
                    width: radius * 2, height: radius * 2)),
                with: .color(Palette.warrior(pulse.warrior).opacity(0.9 * (1 - progress))),
                lineWidth: 2.5)
        }

        // --- Source/dest resolution lines while stepping (ui-spec §3.3) ----
        if !session.isRunning, let record = session.lastRecord {
            drawResolution(record, geometry: geometry, in: &context)
        }

        // --- Process markers (batched: one fill per warrior, not per dot) --
        // Dot size is capped: on Nano-scale cells an uncapped dot ballooned
        // to ~46pt and squatted on the mnemonic text. Large cells anchor the
        // dot in the top-right corner so the instruction stays readable.
        if let engine = session.engine {
            let largeCells = geometry.cell >= 48
            func dotRect(_ base: CGRect, diameter: CGFloat) -> CGRect {
                if largeCells {
                    return CGRect(
                        x: base.maxX - diameter - 4, y: base.minY + 3,
                        width: diameter, height: diameter)
                }
                return CGRect(
                    x: base.midX - diameter / 2, y: base.midY - diameter / 2,
                    width: diameter, height: diameter)
            }
            // Always reserve a marker for each living warrior, even when
            // an earlier queue alone would exhaust the entire drawing budget.
            let alive = engine.aliveWarriors
            var nextByCell: [Int: [Int]] = [:]
            for warrior in alive {
                if let pc = engine.queues[warrior].front {
                    nextByCell[pc, default: []].append(warrior)
                }
            }
            let allowance = max(0, 4_000 / max(1, alive.count) - 1)
            for warrior in alive {
                let queue = engine.queues[warrior]
                guard queue.count > 1 else { continue }
                var dots = Path()
                var seen = Set<Int>()
                for index in 1..<min(queue.count, allowance + 1) {
                    let pc = queue[index]
                    guard seen.insert(pc).inserted else { continue }
                    let base = geometry.rect(pc, gap: gap)
                    dots.addEllipse(in: dotRect(base, diameter: min(base.width * (largeCells ? 0.13 : 0.24), 12)))
                }
                context.fill(dots, with: .color(Palette.warrior(warrior).opacity(0.65)))
            }
            var labelBoxes: [CGRect] = []
            for pc in nextByCell.keys.sorted() {
                guard let warriors = nextByCell[pc] else { continue }
                let base = geometry.rect(pc, gap: gap)
                let diameter = largeCells
                    ? min(base.width * 0.13, 12)
                    : max(4, min(base.width * 0.40, 16))
                let spacing: CGFloat = 2
                let groupWidth = CGFloat(warriors.count) * diameter
                    + CGFloat(warriors.count - 1) * spacing
                for (offset, warrior) in warriors.sorted().enumerated() {
                    let x: CGFloat = largeCells
                        ? base.maxX - groupWidth - 4 + CGFloat(offset) * (diameter + spacing)
                        : base.midX - groupWidth / 2 + CGFloat(offset) * (diameter + spacing)
                    let y: CGFloat = largeCells ? base.minY + 3 : base.midY - diameter / 2
                    let dot = CGRect(x: x, y: y, width: diameter, height: diameter)
                    context.fill(
                        Path(ellipseIn: dot),
                        with: .color(Palette.warrior(warrior)))
                    context.stroke(
                        Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)),
                        with: .color(.white.opacity(engine.nextWarrior == warrior ? 1 : 0.65)),
                        lineWidth: engine.nextWarrior == warrior ? 2 : 1)
                }
                // Keep the starting positions identifiable when animation is
                // off. Co-located queue heads share one label.
                if differentiate || reduceMotion || !interactive || (!session.isRunning && session.position == 0) {
                    let label = warriors.sorted().map { "W\($0 + 1)" }.joined(separator: " ")
                    let text = context.resolve(Text(label).font(.caption.bold()).foregroundColor(.white))
                    let bounds = text.measure(in: size)
                    let width = bounds.width + 8
                    let box = Self.markerLabel(above: base, width: width, in: size, avoiding: labelBoxes)
                    labelBoxes.append(box)
                    let center = CGPoint(x: box.midX, y: box.midY)
                    if !largeCells && abs(center.y - base.midY) > 26 {
                        var leader = Path()
                        leader.move(to: center)
                        leader.addLine(to: CGPoint(x: base.midX, y: base.midY))
                        context.stroke(leader, with: .color(.white), lineWidth: 1)
                    }
                    context.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(.black.opacity(0.9)))
                    context.draw(text, at: center)
                }
            }
        }
    }

    /// Adjacent queue heads need distinct labels even when the cells are
    /// just a few points apart. Try both sides before moving further out.
    static func markerLabel(above cell: CGRect, width: CGFloat, in size: CGSize, avoiding boxes: [CGRect]) -> CGRect {
        let x = min(size.width - width, max(0, cell.midX - width / 2))
        let offset = cell.height >= 42 ? cell.height / 2 + 10 : 19
        for row in 0...boxes.count {
            for sign: CGFloat in [-1, 1] {
                let y = cell.midY + sign * (offset + CGFloat(row) * 20) - 9
                let rect = CGRect(x: x, y: y, width: width, height: 18)
                if y >= 0, rect.maxY <= size.height, !boxes.contains(where: rect.intersects) { return rect }
            }
        }
        return CGRect(x: x, y: max(0, min(cell.midY - 9, size.height - 18)), width: width, height: 18)
    }

    /// Opcode-class glyphs for semantic zoom L1 (⚠︎OPEN U4's working set).
    static func glyph(for opcode: Opcode) -> String {
        switch opcode {
        case .dat: "✕"
        case .mov: "▸"
        case .add, .sub, .mul, .div, .mod: "±"
        case .jmp, .jmz, .jmn, .djn, .djz, .jmg: "↑"
        case .spl: "⑂"
        case .seq, .sne, .slt: "?"
        case .nop: "·"
        case .ldp, .stp: "◇"
        }
    }

    /// Lines from the executed cell to the resolved A and B addresses, with
    /// rings on the endpoints. (Straight lines; on the grid, curved
    /// wraparound arcs remain a polish item — on the ring the problem
    /// dissolves: every line is a wrap-free chord through the disc.)
    private func drawResolution<G: CoreGeometry>(
        _ record: StepRecord, geometry: G, in context: inout GraphicsContext
    ) {
        let from = geometry.center(record.pc)
        for event in record.events {
            guard case .operandResolved(let side, let mode, _, _, let final, _) = event,
                  mode != .immediate, final != record.pc else { continue }
            let to = geometry.center(final)
            var line = Path()
            line.move(to: from)
            line.addLine(to: to)
            let color: Color = side == .a ? .white : Palette.warrior(record.warrior)
            context.stroke(
                line, with: .color(color.opacity(0.35)),
                style: StrokeStyle(lineWidth: 1.5, dash: side == .a ? [4, 3] : []))
            context.stroke(
                Path(ellipseIn: CGRect(
                    x: to.x - geometry.markerScale * 0.5, y: to.y - geometry.markerScale * 0.5,
                    width: geometry.markerScale, height: geometry.markerScale)),
                with: .color(color.opacity(0.7)),
                lineWidth: 1.5)
        }
    }
}
