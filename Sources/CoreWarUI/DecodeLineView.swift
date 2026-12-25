/// Decode line strip under the core view (ui-spec §5): full narration while
/// paused/slow, aggregate ticker at speed.

import SwiftUI
import CoreWarKit

public struct DecodeLineView: View {
    private let session: BattleSession

    public init(session: BattleSession) {
        self.session = session
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
            .lineLimit(session.isRunning ? 1 : nil)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.06))
    }

    private var text: String {
        let fastMode = session.isRunning && session.speedIndex >= 5
        if fastMode, let engine = session.engine {
            return DecodeLine.ticker(
                cycle: engine.cycle,
                names: session.warriorNames,
                processCounts: engine.queues.map(\.count),
                rate: session.recentRate)
        }
        if let record = session.lastRecord {
            let detail = DecodeLine.format(
                record, names: session.warriorNames,
                coreSize: session.config.coreSize)
            return session.isRunning ? detail : detail + nextTurn
        }
        switch session.phase {
        case .loaded: return "Ready — Space to run · . to step" + nextTurn
        case .setup: return "Fix assembly errors in the editor, then Load"
        default: return nextTurn
        }
    }

    private var nextTurn: String {
        guard let engine = session.engine, let id = engine.nextWarrior,
              let pc = engine.queues[id].front else { return "" }
        return "  ·  Next W\(id + 1) \(session.slots[id].displayName) @ \(pc)"
    }
}
