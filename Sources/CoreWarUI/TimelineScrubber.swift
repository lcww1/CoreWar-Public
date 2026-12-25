/// Timeline scrubber per ui-spec §4.3: drag anywhere in the recorded history.
/// Markers: eliminations (warrior-color ticks), pokes (branch diamonds).
/// Determinism makes scrubbing non-destructive — resuming from anywhere
/// replays the identical future.

import SwiftUI

/// Thin stacked bar of core ownership share per warrior (ui-spec §10),
/// derived from the render model's last-writer state.
public struct OwnershipStrip: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !session.isRunning)) { _ in
            // Redraw after a manual step or seek, with no idle polling.
            let _ = session.isRunning ? nil : session.render.activity.lastChange
            let counts = ownership
            VStack(spacing: 2) {
                if differentiate {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 103), spacing: 4)], spacing: 2) {
                        ForEach(counts.indices, id: \.self) { index in
                            Text(verbatim: "W\(index + 1)  \(counts[index])")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.top, 3)
                }
                Canvas { context, size in
                    let total = CGFloat(max(1, session.render.coreSize))
                    var x: CGFloat = 0
                    for (index, count) in counts.enumerated() where count > 0 {
                        let width = size.width * CGFloat(count) / total
                        context.fill(
                            Path(CGRect(x: x, y: 0, width: width, height: size.height)),
                            with: .color(Palette.warrior(index).opacity(0.85)))
                        x += width
                    }
                }
                .frame(height: 5)
            }
            .background(Palette.coreBackground)
            .accessibilityRepresentation {
                let summary = counts.enumerated().map { index, count in
                    "W\(index + 1), \(count) \(count == 1 ? "cell" : "cells")"
                }.joined(separator: ". ")
                Text(verbatim: "Core ownership. " + summary)
            }
        }
        .help("Share of the core last written by each warrior")
    }

    private var ownership: [Int] {
        var counts = Array(repeating: 0, count: session.slots.count)
        for owner in session.render.owner where counts.indices.contains(Int(owner)) {
            counts[Int(owner)] += 1
        }
        return counts
    }
}

public struct TimelineScrubber: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    private let padding: CGFloat = 8
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    public var body: some View {
        // Recorder is deliberately unobserved. Read the position even before
        // the first record, so the empty track becomes focusable after Step.
        let _ = session.position
        GeometryReader { proxy in
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard session.tip > 0 else { return }
                        focused = true
                        session.pause()
                        let fraction = (value.location.x - padding) / max(1, proxy.size.width - 2 * padding)
                        let target = Int((Double(fraction) * Double(session.tip)).rounded())
                        session.seek(to: target)
                    })
        }
        .frame(height: 24)
        .background(Color.primary.opacity(0.06))
        .focusable(session.tip > 0, interactions: .edit)
        .focused($focused)
        .onChange(of: session.playbackFocusRequest) {
            if session.playbackFocusRequest == .timeline {
                session.playbackFocusRequest = nil
                focused = true
            }
        }
        .onKeyPress(.escape) {
            session.playbackFocusRequest = .core
            return .handled
        }
        .onKeyPress(.leftArrow) { session.seek(to: session.position - 1); return .handled }
        .onKeyPress(.rightArrow) { session.seek(to: session.position + 1); return .handled }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { Double(session.position) }, set: {
                session.seek(to: Int($0.rounded()))
            }), in: 0...Double(max(1, session.tip))) {
                Text("Battle timeline")
            }
            .disabled(session.tip == 0)
            .accessibilityValue("Instruction \(session.position) of \(session.tip), cycle \(session.viewedCycle)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: session.seek(to: session.position + 1)
                case .decrement: session.seek(to: session.position - 1)
                @unknown default: break
                }
            }
        }
        .help("Battle timeline — drag or use left and right arrows to review recorded instructions")
    }

    private func x(for step: Int, width: CGFloat) -> CGFloat {
        guard session.tip > 0 else { return padding }
        return padding + (width - 2 * padding) * CGFloat(step) / CGFloat(session.tip)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let midY = size.height / 2
        var track = Path()
        track.move(to: CGPoint(x: padding, y: midY))
        track.addLine(to: CGPoint(x: size.width - padding, y: midY))
        context.stroke(track, with: .color(.primary.opacity(0.3)), lineWidth: 3)

        guard session.tip > 0 else { return }

        // Recorded extent (everything is scrubbable).
        var recorded = Path()
        recorded.move(to: CGPoint(x: padding, y: midY))
        recorded.addLine(to: CGPoint(x: x(for: session.tip, width: size.width), y: midY))
        context.stroke(recorded, with: .color(.primary.opacity(contrast == .increased ? 1 : 0.55)), lineWidth: 3)

        // Elimination ticks.
        for elimination in session.recorder.eliminations {
            let tickX = x(for: elimination.step, width: size.width)
            var tick = Path()
            tick.move(to: CGPoint(x: tickX, y: 3))
            tick.addLine(to: CGPoint(x: tickX, y: size.height - 3))
            context.stroke(
                tick, with: .color(.primary), lineWidth: 4)
            context.stroke(
                tick, with: .color(Palette.warrior(elimination.warrior)), lineWidth: 2)
        }

        // Poke branch diamonds.
        for poke in session.recorder.pokes {
            let pokeX = x(for: poke.step, width: size.width)
            let r: CGFloat = 3.5
            var diamond = Path()
            diamond.move(to: CGPoint(x: pokeX, y: midY - r))
            diamond.addLine(to: CGPoint(x: pokeX + r, y: midY))
            diamond.addLine(to: CGPoint(x: pokeX, y: midY + r))
            diamond.addLine(to: CGPoint(x: pokeX - r, y: midY))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(.primary.opacity(0.9)))
        }

        // Cursor.
        let cursorX = x(for: session.position, width: size.width)
        var cursor = Path()
        cursor.move(to: CGPoint(x: cursorX, y: 1))
        cursor.addLine(to: CGPoint(x: cursorX, y: size.height - 1))
        context.stroke(cursor, with: .color(.primary), lineWidth: 2)
        context.fill(
            Path(ellipseIn: CGRect(x: cursorX - 3.5, y: midY - 3.5, width: 7, height: 7)),
            with: .color(.primary))
    }
}
