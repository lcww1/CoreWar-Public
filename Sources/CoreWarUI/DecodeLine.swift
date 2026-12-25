/// Decode line per ui-spec §5: the executed instruction in resolved, human
/// terms — rendered purely from event payloads, never re-implementing engine
/// semantics. (Phrasing templates are ⚠︎OPEN U7; refined with real fights.)

import Foundation
import CoreWarKit

public enum DecodeLine {

    /// Paused/stepping mode: full resolution narration of one StepRecord.
    public static func format(_ record: StepRecord, names: [String], coreSize: Int) -> String {
        var parts: [String] = []
        let name = record.warrior < names.count ? names[record.warrior] : "?"
        parts.append("W\(record.warrior + 1) \(name)")
        parts.append("c\(grouped(record.cycle))")
        parts.append("\(record.pc): \(record.instruction)")

        if let a = operandChain(.a, record, coreSize: coreSize) { parts.append("A:" + a) }
        if let b = operandChain(.b, record, coreSize: coreSize) { parts.append("B:" + b) }
        if let action = actionSummary(record) { parts.append(action) }
        parts.append(queueSummary(record))
        return parts.joined(separator: " · ")
    }

    /// Fast-run mode: aggregate ticker (ui-spec §5).
    public static func ticker(
        cycle: Int, names: [String], processCounts: [Int], rate: Double
    ) -> String {
        var parts = ["c\(grouped(cycle))"]
        for (index, count) in processCounts.enumerated() {
            let name = index < names.count ? names[index] : "W\(index + 1)"
            parts.append("\(name) \(grouped(count)) proc\(count == 1 ? "" : "s")")
        }
        if rate > 0 {
            parts.append("\(rateString(rate)) ips")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Components

    private static func operandChain(
        _ side: OperandSide, _ record: StepRecord, coreSize: Int
    ) -> String? {
        for event in record.events {
            guard case .operandResolved(side, let mode, let raw, let mid, let final, _) = event else {
                continue
            }
            let token = "\(mode.token)\(signed(raw, coreSize))"
            switch mode {
            case .immediate:
                return token
            case .direct:
                return "\(token)→\(final)"
            default:
                let midText = mid.map { "[\($0)]" } ?? "[?]"
                return "\(token)→\(midText)→\(final)"
            }
        }
        return nil
    }

    private static func actionSummary(_ record: StepRecord) -> String? {
        var writes: [String] = []
        var death: String? = nil
        for event in record.events {
            switch event {
            case .coreWrite(let address, let before, let after, let cause):
                switch cause {
                case .moveDest:
                    writes.append("wrote \(address)")
                case .arith:
                    writes.append("\(address): \(before.aValue),\(before.bValue) → \(after.aValue),\(after.bValue)")
                case .decrement:
                    writes.append("decremented \(address) (\(after.aValue),\(after.bValue))")
                case .increment:
                    writes.append("incremented \(address)")
                }
            case .pspaceWrite(_, let index, _, let after):
                writes.append("P[\(index)] ← \(after)")
            case .pspaceRead(_, let index):
                writes.append("read P[\(index)]")
            case .processDied(_, _, let cause):
                death = cause == .executedDAT ? "process died (DAT)" : "process died (divide by zero)"
            case .warriorEliminated(let warrior, _):
                death = (death ?? "") + " — W\(warrior + 1) eliminated"
            default:
                break
            }
        }
        let text = (writes + (death.map { [$0] } ?? [])).joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    private static func queueSummary(_ record: StepRecord) -> String {
        var queued: [Int] = []
        var split = false
        for event in record.events {
            if case .taskQueued(_, let address, let reason) = event {
                queued.append(address)
                if reason == .split { split = true }
            }
        }
        if queued.isEmpty { return "▸ —" }
        let list = queued.map(String.init).joined(separator: ", ")
        return split ? "▸ split → \(list)" : "▸ queued \(list)"
    }

    /// Display normalized values in signed form for readability: 7998 → -2.
    static func signed(_ value: Int, _ coreSize: Int) -> Int {
        value > coreSize / 2 ? value - coreSize : value
    }

    private static func grouped(_ n: Int) -> String {
        // Fixed locale: decode-line output is stable regardless of system locale.
        n.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }

    private static func rateString(_ rate: Double) -> String {
        switch rate {
        case ..<1_000: String(Int(rate))
        case ..<1_000_000: String(format: "%.1fk", rate / 1_000)
        default: String(format: "%.1fM", rate / 1_000_000)
        }
    }
}
