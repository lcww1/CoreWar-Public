import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct ImpLessonTests {
    @Test func splitQueuesParentBeforeChildAndBothReadTheSameMemory() throws {
        let frames = try ImpTrial(.pair).run().frames
        #expect(frames[1].cells[2] == .dat)
        #expect(frames[1].order == "A at 1 → B at 2")
        #expect(frames[2].cells[2] == .mov)
        #expect(frames[2].order == "B at 2 → A at 2")
        #expect(frames[3].order == "A at 2 → B at 3")
        #expect(frames[3].destination == 3 && frames[4].destination == 3)
        #expect(frames[1...6].compactMap(\.writer) == ["A", "A", "B", "A", "B", "A"])
        #expect(frames[1...6].compactMap(\.destination) == [2, 3, 3, 4, 4])
        #expect(frames[6].order == "B at 4 → A at 4")
    }

    @Test func compareEqualTurnBudgets() throws {
        let solo = try ImpTrial(.solo).run().frames
        let pair = try ImpTrial(.pair).run().frames
        let far = try ImpTrial(.far).run().frames
        #expect(solo[4].cells.filter { $0 == .mov }.count == 4)
        #expect(solo[4].order == "A at 4")
        #expect(far[2].order == "B at 3 → A at 2")
        #expect(far[2].cells[3] == .dat)
        #expect(far[3].order == "A at 2")
        #expect(far[3].destination == nil && far[3].writer == "B")
        #expect([solo, pair, far].map { $0[6].farthest } == [6, 4, 5])
    }

    @Test func clockReadsTheCurrentCellAndIgnoresLateWrites() throws {
        for (launch, firstSave) in [(ImpTrial.Launch.solo, 8), (.pair, 13), (.far, 9)] {
            for ticks in ImpTrial.ticks {
                let trial = try ImpTrial(launch, deadline: ticks).run()
                let last = try #require(trial.frames.last)
                let saved = ticks >= firstSave
                #expect(trial.saved == saved)
                #expect(trial.decision == (saved ? firstSave : ticks + 1))
                #expect(last.clockInstruction == (saved ? .mov : .dat))
                #expect(trial.outcome.reason == (saved ? .cycleLimit : .lastStanding))
                #expect(trial.outcome.cycle == (saved ? 20 : ticks))
                #expect(last.cells[9] == (saved ? .mov : .dat))
                #expect(trial.outcome.survivors == (saved ? [0, 1] : [0]))
                if ticks == firstSave - 1 {
                    #expect(last.destination == 8 && last.cells[8] == .mov)
                    #expect(!trial.saved)
                }
            }
        }
    }

    @MainActor @Test func practiceRetriesComparisonAndRestart() {
        let lesson = ImpLesson()
        lesson.predict(0)
        lesson.advance()
        #expect(lesson.stage == .trail && !lesson.answered)
        for answer in [1, 0, 2, 0, 1] {
            lesson.predict(answer)
            #expect(lesson.answered && lesson.turn == lesson.end)
            lesson.advance()
        }
        #expect(lesson.stage == .lab)
        lesson.seek(99)
        #expect(lesson.turn == 0)
        lesson.predict(1)
        #expect(lesson.answered && lesson.turn == 10)
        lesson.configure(ImpTrial(.far))
        #expect(lesson.previous?.contains("stopped") == true && lesson.choice == nil)
        lesson.predict(1)
        #expect(!lesson.answered && lesson.turn == 9)
        lesson.predict(0)
        #expect(lesson.answered)
        lesson.seek(-10)
        #expect(lesson.turn == 0)
        lesson.back()
        #expect(lesson.stage == .distance && lesson.turn == 2 && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .trail && lesson.trial.launch == .solo && lesson.turn == 4)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["IMP_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["IMP_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A browser regression can compare each displayed turn to the live engine.
        struct Snapshot: Encodable {
            let order: String
            let cells: [String]
            let destination: Int
            let clock: String
        }
        var traces = [String: [Snapshot]]()
        for launch in ImpTrial.Launch.allCases {
            for ticks in ImpTrial.ticks {
                let replay = try ImpTrial(launch, deadline: ticks).run()
                traces["\(launch.rawValue)-\(ticks)"] = replay.frames.map {
                    Snapshot(order: $0.order, cells: $0.cells.map(\.mnemonic),
                             destination: $0.destination ?? -1, clock: $0.clock)
                }
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in ImpLesson.Stage.allCases {
            let lesson = ImpLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(ImpTrial(.far))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = ImpLessonView(lesson: lesson).frame(width: 810, height: 590)
                .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            host.frame = frame
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            host.layoutSubtreeIfNeeded()
            try StoreScreenshots.writePNG(host, to: folder.appendingPathComponent("\(stage.rawValue).png"))
            window.contentView = nil
        }
    }
}
