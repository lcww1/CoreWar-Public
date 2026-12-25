/// Round-end banner (ui-spec §11) and the first-run hint (ui-spec §14).

import SwiftUI
import CoreWarKit

public struct RoundEndBanner: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        if let outcome = session.engine?.outcome {
            VStack(spacing: 14) {
                Text(title(outcome))
                    .font(.largeTitle.bold())
                Text(subtitle(outcome))
                    .foregroundStyle(.secondary)
                if outcome.survivors.count > 1 {
                    ConversionSummary(session: session)
                }
                HStack(spacing: 12) {
                    Button("Explore the core") { session.roundEndAcknowledged = true }
                        .keyboardShortcut(.cancelAction)
                        .help("Dismiss and inspect the final state — scrub, click cells, read the post-mortem (Esc)")
                    Button("Rewatch") { session.rewatch() }
                        .help("Rewind this exact battle, including any edits to the core")
                    Button("New Seed") { session.rollNewSeed() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(28)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 20)
        }
    }

    private func title(_ outcome: RoundOutcome) -> String {
        if session.slots.count == 1 {
            return outcome.survivors.isEmpty ? "Warrior died" : "Warrior survived"
        }
        if outcome.survivors.count == 1 {
            let name = session.warriorNames[outcome.survivors[0]]
            return "\(name) wins!"
        }
        return "Tie"
    }

    private func subtitle(_ outcome: RoundOutcome) -> String {
        let cycleText = "cycle \(outcome.cycle.formatted(.number.grouping(.automatic)))"
        switch outcome.reason {
        case .lastStanding:
            return outcome.survivors.isEmpty
                ? "died at \(cycleText)" : "last standing · \(cycleText)"
        case .cycleLimit:
            return "cycle limit reached · \(cycleText)"
        }
    }
}

/// Per-warrior conversion lines for tie/stasis banners: process counts,
/// intact original code, and whose writes each warrior is executing.
public struct ConversionSummary: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(session.conversionReports(), id: \.warrior) { report in
                HStack(spacing: 6) {
                    Circle()
                        .fill(Palette.warrior(report.warrior))
                        .frame(width: 8, height: 8)
                    Text(line(for: report))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func line(for report: BattleSession.ConversionReport) -> String {
        let name = session.warriorNames[report.warrior]
        var parts = [
            "\(name) — \(report.processes) process\(report.processes == 1 ? "" : "es")",
            "\(report.intactCells)/\(report.totalCells) original cells intact",
        ]
        switch report.nextCode {
        case .eliminated: parts.append("eliminated")
        case .userEdit: parts.append("next instruction edited by you")
        case .untouched: parts.append("next instruction on untouched core")
        case .original(let author):
            parts.append(author == report.warrior ? "running original code"
                         : "running \(session.warriorNames[author])’s original code")
        case .write(let author):
            parts.append(author == report.warrior ? "running its own rewrites"
                         : "running code written by \(session.warriorNames[author])")
        }
        return parts.joined(separator: " · ")
    }
}

/// Stasis banner: the state provably repeats, so the outcome is decided even
/// though the round hasn't formally ended (a warrior only dies by running out
/// of processes — engine-spec §4).
public struct StasisBanner: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        if let info = session.stasisInfo {
            VStack(alignment: .leading, spacing: 12) {
                Label("Stasis — provable tie", systemImage: "arrow.triangle.2.circlepath")
                    .font(.title2.bold())
                Text("The battle state at c\(info.repeatCycle) is identical to c\(info.firstCycle) — the fight repeats every \(info.period) cycles, forever. Warriors only die by running out of processes, and every survivor still has some, so this is a guaranteed tie under the rules.")
                    .font(.callout)
                    .frame(maxWidth: 430, alignment: .leading)
                ConversionSummary(session: session)
                HStack(spacing: 12) {
                    Button("Run to the formal tie") { session.runToFormalTie() }
                        .buttonStyle(.borderedProminent)
                    Button("Keep watching") { session.stasisAcknowledged = true }
                }
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 20)
        }
    }
}

/// Advisory stalemate hint: heuristic, deliberately quieter than the two
/// banners — a note, not a verdict. The stasis proof supersedes it (the
/// session's visibility logic guarantees they never show together).
public struct StalemateHintView: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Probably a stalemate", systemImage: "hourglass")
                .font(.headline)
            Text("Every surviving army is saturated at the process cap and nothing has died for \(session.deathlessCycles.formatted()) cycles — this is almost certainly heading to the cycle-limit tie. A hint, not a proof: the round keeps running.")
                .font(.callout)
                .frame(maxWidth: 430, alignment: .leading)
            HStack(spacing: 12) {
                Button("Run to the end") { session.acceptStalemateHint() }
                    .buttonStyle(.borderedProminent)
                    .help("Fast-forward to the formal outcome (⌘⏎)")
                Button("Keep watching") { session.stalemateHintDismissed = true }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 12)
    }
}

/// "VIEWING c N / latest c M" badge while time-traveling (ui-spec §4.3).
public struct ViewingBadge: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
            Text("viewing c\(session.viewedCycle) · latest c\(latestCycle)")
                .font(.caption.monospacedDigit())
            Button("Latest") {
                session.seek(to: session.tip)
            }
            .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var latestCycle: Int {
        session.recorder.records.last?.cycle ?? 0
    }
}

public struct HintOverlay: View {
    @Environment(\.openWindow) private var openWindow
    public init() {}

    public var body: some View {
        HStack(spacing: 14) {
            hint("Space", "run")
            hint(".", "step")
            hint("⌘R", "reset")
            Button("5-minute lesson", systemImage: "graduationcap.fill") {
                openWindow(id: IntroLessonView.windowID)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, 14)
    }

    private func hint(_ key: String, _ action: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.caption.weight(.semibold).monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            Text(action)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
