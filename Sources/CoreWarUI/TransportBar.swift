/// Transport bar per ui-spec §4.1 (amended v0.2): slimmed to fit a 13″
/// display without compression — icon-only buttons, compact fixed-slot cycle
/// readout, constant-size phase badge. The seed field lives in the sidebar's
/// Battle section. Nothing here changes intrinsic size at runtime.

import SwiftUI
import CoreWarKit

public struct TransportBar: View {
    @Bindable private var session: BattleSession
    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                playback
                speed
                Spacer(minLength: 8)
                status
            }
            VStack(spacing: 6) {
                HStack {
                    playback
                    Spacer()
                    speed
                }
                status.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var playback: some View {
        HStack(spacing: 8) {
            Button {
                session.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .accessibilityLabel("Load current warriors")
            .help("Load current warriors and settings (⌘R)")

            Button {
                session.rollNewSeed()
            } label: {
                Image(systemName: "die.face.5")
            }
            .accessibilityLabel("New seed")
            .help("New seed — re-roll placement and reset (⌘⇧R)")

            Divider().frame(height: 18)

            Button {
                session.stepBack()
            } label: {
                Image(systemName: "backward.frame.fill")
            }
            .disabled(!session.canStepBack)
            .accessibilityLabel("Step back one instruction")
            .help("Step back one instruction (, or ←)")

            Button {
                session.toggleRun()
            } label: {
                Image(systemName: session.isRunning ? "pause.fill" : "play.fill")
                    .frame(width: 16)
            }
            .disabled(session.engine == nil || session.phase == .ended)
            .accessibilityLabel(session.isRunning ? "Pause" : "Run")
            .help(session.isRunning ? "Pause (Space)" : "Run (Space)")

            Button {
                session.stepOnce()
            } label: {
                Image(systemName: "forward.frame.fill")
            }
            .disabled(!session.canStep)
            .accessibilityLabel("Step one instruction")
            .help("Step one instruction (.)")

            Button {
                session.stepCycle()
            } label: {
                Image(systemName: "forward.fill")
            }
            .disabled(!session.canStep)
            .accessibilityLabel("Step one cycle")
            .help("Finish this cycle or stop at a pause condition (>)")

            Button {
                session.runToEnd()
            } label: {
                Image(systemName: "forward.end.fill")
            }
            .disabled(session.engine == nil || session.phase == .ended)
            .accessibilityLabel("Run to end of round")
            .help("Fast-forward to the end of the round (⌘⏎)")
        }
    }

    private var speed: some View {
        HStack(spacing: 6) {
            Slider(
                value: speedBinding,
                in: 0...Double(BattleSession.speedDetents.count - 1),
                step: 1)
                .frame(width: 100)
                .accessibilityLabel("Playback speed")
                .accessibilityValue(BattleSession.speedDetents[session.speedIndex].map {
                    "\(Int($0)) instructions per second"
                } ?? "Maximum")
                .help("Speed (instructions per second)")
            Text(BattleSession.speedLabel(session.speedIndex))
                .font(.caption.monospacedDigit())
                .frame(width: 30, alignment: .leading)
                .accessibilityHidden(true)
                .foregroundStyle(.secondary)
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            // Fixed slot so the growing number never reflows the row.
            Text("c \(session.engine?.cycle ?? 0, format: .number.grouping(.automatic))")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 76, alignment: .trailing)
                .accessibilityLabel("Cycle \(session.viewedCycle)")
                .help("Current cycle")

            // Grid ⇄ Ring.
            Button {
                session.ringViewPreferred.toggle()
            } label: {
                Image(systemName: "circle.dotted")
                    .foregroundStyle(session.ringViewPreferred ? Color.accentColor : .secondary)
            }
            .frame(width: 34)
            .accessibilityLabel(session.ringViewPreferred ? "Show grid" : "Show ring")
            .help(session.ringViewPreferred
                ? "Grid view (⌘⌥R)"
                : "Ring view — the core as the closed ring it really is (⌘⌥R)")

            // Give the native menu a title. An image-only custom label can
            // revert to the symbol name when another window resigns focus.
            Menu("Pause conditions", systemImage: "flag") {
                Toggle("Pause on elimination", isOn: $session.pauseOnElimination)
                Toggle("Detect stasis (provable ties)", isOn: $session.detectStasis)
                Button("Clear \(session.watchedCells.count) watchpoint(s)") { session.clearWatchpoints() }
                .disabled(session.watchedCells.isEmpty)
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .frame(width: 34)
            .overlay(alignment: .topTrailing) {
                if !session.armedWatchCells.isEmpty || session.pauseAtCycle != nil {
                    Circle()
                        .fill(.yellow)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityLabel("Pause conditions")
            .accessibilityValue(pauseSummary)
            .help("Pause conditions. \(pauseSummary). Set a cycle in the sidebar.")

            phaseBadge
        }
    }

    private var pauseSummary: String {
        let count = session.armedWatchCells.count
        var conditions = [count == 1 ? "1 armed watchpoint" : "\(count) armed watchpoints"]
        if session.pauseOnElimination { conditions.append("Pause on elimination") }
        if session.detectStasis { conditions.append("Detect stasis") }
        if let cycle = session.pauseAtCycle { conditions.append("Pause at cycle \(cycle)") }
        return conditions.joined(separator: ". ")
    }

    private var speedBinding: Binding<Double> {
        Binding(
            get: { Double(session.speedIndex) },
            set: { session.speedIndex = Int($0.rounded()) })
    }

    private var phaseBadge: some View {
        let (label, color): (String, Color) = switch session.phase {
        case .setup: ("errors", .red)
        case .loaded: ("ready", .blue)
        case .running: ("running", .green)
        case .paused: ("paused", .orange)
        case .ended: ("ended", .secondary)
        }
        // Constant badge size: start/stop must not reflow the row.
        return Text(label)
            .font(.caption.weight(.medium))
            .frame(width: 58)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(.primary)
    }
}
