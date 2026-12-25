import Accessibility
import CoreWarKit
import Foundation

/// Restrict priority speech to explicit requests. Incidental updates during
/// playback should never interrupt the student or build a queue of old steps.
@MainActor
func announceFeedback(_ message: String) {
    var text = AttributedString(message)
    text.accessibilitySpeechAnnouncementPriority = .high
    // Let the key event and field-selection changes finish before speaking.
    Task { @MainActor in
        await Task.yield()
        AccessibilityNotification.Announcement(text).post()
    }
}

extension AddressMode {
    var spokenName: String {
        switch self {
        case .immediate: "immediate"
        case .direct: "direct"
        case .aIndirect: "A indirect"
        case .bIndirect: "B indirect"
        case .aPredecrement: "A predecrement"
        case .bPredecrement: "B predecrement"
        case .aPostincrement: "A postincrement"
        case .bPostincrement: "B postincrement"
        }
    }
}

extension Instruction {
    /// Reading "$1" as currency, or omitting a "#" at low punctuation
    /// verbosity, changes what a Redcode student hears about the operand.
    var spokenDescription: String {
        "\(opcode.mnemonic).\(modifier.token), \(aMode.spokenName) \(aValue), \(bMode.spokenName) \(bValue)"
    }
}
