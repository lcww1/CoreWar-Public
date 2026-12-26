import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct HitLessonTests {
    @Test func oneTurnEitherSide() throws {
        let trial = HitTrial()
        let code = try trial.programs()
        #expect(code.first == Library.entry("impring")?.source)
        let early = try HitTrial(shot: 6).run()
        let hit = try trial.run()
        let late = try HitTrial(shot: 8).run()
        #expect(early.frames[6].states == ["DAT", "MOV", "MOV"])
        #expect(hit.frames[6].states == ["DAT", "MOV", "DAT"])
        #expect(hit.frames[6].queue == [58, 5, 32])
        #expect(hit.frames[7].queue == [5, 32])
        #expect(late.frames[7].states == ["MOV", "MOV", "DAT"])
        #expect(late.frames[7].queue == [5, 32, 59])
        #expect(early.result == .early && hit.result == .hit && late.result == .late)
    }

    @Test func missingCopiesEndTheRound() throws {
        let frames = try HitTrial().run().frames
        #expect(frames[7].write == nil && frames[7].cells == ["MOV", "DAT"])
        #expect(frames[8].pc == 5 && frames[8].write == 32)
        #expect(frames[9].pc == 32 && frames[9].write == 59)
        #expect(frames[9].queue == [6, 33] && frames[9].cells == ["DAT", "DAT"])
        #expect(frames[10].queue == [33] && frames[11].queue.isEmpty)
        #expect(frames[11].timer == "No move. The round has ended.")
    }

    @Test func allTargetsAndFiringTurns() throws {
        var turns = 0
        for (index, target) in HitTrial.targets.enumerated() {
            for shot in HitTrial.shots {
                let run = try HitTrial(target: target, shot: shot).run()
                let write = 7 + index
                let expected: HitTrial.Result = shot == write ? .hit : shot < write ? .early : .late
                #expect(run.result == expected && run.reveal == max(shot, write + 1))
                #expect(run.frames.filter(\.fired).map(\.turn) == [shot])
                #expect(run.frames[write - 1].write == target && run.frames[write].pc == target)
                #expect(run.frames.last?.queue.count == (expected == .hit ? 0 : 3))
                #expect(run.outcome.survivors == (expected == .hit ? [1] : [0, 1]))
                if expected == .hit {
                    #expect(run.frames.count == (target == 5 ? 11 : 12))
                } else {
                    #expect(run.frames.count == 13 && run.outcome.reason == .cycleLimit)
                }
                turns += run.frames.count
            }
        }
        #expect(turns == 269)
        #expect(throws: HitTrial.TraceError.self) { try HitTrial(target: 57).run() }
        #expect(throws: HitTrial.TraceError.self) { try HitTrial(shot: 4).run() }
    }

    @Test @MainActor func predictionsAndRapidChanges() {
        let lesson = HitLesson()
        for (index, answer) in [1, 0, 1, 0, 2].enumerated() {
            lesson.predict((answer + 1) % 3)
            lesson.advance()
            lesson.seek(25)
            #expect(!lesson.answered && lesson.turn == [6, 6, 7, 8, 7][index])
            lesson.predict(answer)
            #expect(lesson.answered && lesson.turn == [7, 7, 8, 12, 8][index])
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.end == 4)
        lesson.predict(2)
        #expect(!lesson.answered && lesson.end == 12)
        for shot in [6, 7, 8, 9, 11, 5] {
            lesson.configure(HitTrial(shot: shot))
            #expect(lesson.previous != nil && lesson.choice == nil && lesson.turn == 4)
            lesson.predict(shot < 7 ? 0 : shot == 7 ? 1 : 2)
            #expect(lesson.answered && lesson.turn == max(8, shot))
        }
        lesson.configure(HitTrial(target: 5, shot: 8))
        lesson.predict(1)
        lesson.seek(20)
        #expect(lesson.turn == 11 && lesson.frame?.queue == [])
        lesson.back()
        #expect(lesson.stage == .late && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .early && lesson.turn == 6 && lesson.trial.shot == 6)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIT_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["HIT_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var traces = [String: [HitTrial.Frame]]()
        for shot in HitTrial.shots {
            for target in HitTrial.targets {
                traces["\(target)-\(shot)"] = try HitTrial(target: target, shot: shot).run().frames
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in HitLesson.Stage.allCases {
            let lesson = HitLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(HitTrial(target: 32, shot: 9))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = HitLessonView(lesson: lesson).frame(width: 810, height: 590)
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
