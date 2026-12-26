import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct GeminiLessonTests {
    @Test func copiedValueIsALiveSnapshot() throws {
        let trial = GeminiTrial()
        let code = try trial.programs()
        #expect(code.first == Library.entry("gemini")?.source)
        let frames = try trial.run().frames
        #expect(frames.prefix(7).map(\.turn) == [0, 1, 3, 6, 45, 46, 47])
        #expect(frames.prefix(7).map(\.moment) == [.start, .first, .add, .copy, .prepare, .jump, .first])
        #expect(frames.prefix(7).map(\.pointer) == [99, 99, 100, 100, 101, 101, 100])
        #expect(frames[2].stored == nil && frames[3].stored == 100)
        #expect(frames[3].base == 100 && frames[5].landing == 102 && frames[6].base == 201)
    }

    @Test func secondJumpAndRepair() throws {
        let follow = try GeminiTrial().run()
        let fixed = try GeminiTrial(plan: .fixed).run()
        let reset = try GeminiTrial(plan: .reset).run()
        #expect(follow.path == "2 → 102 → 203" && !follow.stopped)
        #expect(fixed.path == "2 → 102 → 202" && fixed.stopped)
        #expect(fixed.frames.last?.base == 201 && fixed.frames.last?.turn == 93)
        #expect(reset.path == fixed.path && !reset.stopped)
        #expect(reset.frames[3].stored == 100 && reset.frames[4].stored == 99)
        #expect(reset.frames[6].base == 200 && reset.frames.last?.turn == 93)
    }

    @Test func everyLandingIncludingWrap() throws {
        for plan in GeminiTrial.Plan.allCases {
            for goal in GeminiTrial.hops {
                let trial = GeminiTrial(plan: plan, goal: goal)
                let replay = try trial.run()
                let stopped = plan == .fixed
                let n = stopped ? 2 : goal
                let drift = plan == .follow ? n * (n - 1) / 2 : 0
                #expect(replay.address == (2 + 100 * n + drift) % 800)
                #expect(replay.stopped == stopped && replay.frames.count == 5 * n + 2)
                #expect(replay.frames.last?.turn == n * 46 + 1)
                #expect(replay.outcome.cycle == (stopped ? 92 : trial.config.maxCycles))
                #expect(replay.outcome.reason == (stopped ? .lastStanding : .cycleLimit))
                #expect(replay.outcome.survivors == (stopped ? [1] : [0, 1]))
                for frame in replay.frames where frame.moment == .copy {
                    #expect(frame.stored == (plan == .reset ? 100 : 99 + frame.hop))
                }
            }
        }
    }

    @Test @MainActor func navigationAndLab() {
        let lesson = GeminiLesson()
        lesson.seek(200)
        #expect(lesson.position == 0)
        for answer in [1, 0, 2, 1, 0] {
            lesson.predict(answer == 0 ? 1 : 0)
            lesson.advance()
            #expect(!lesson.answered && lesson.position == lesson.stage.opening)
            lesson.predict(answer)
            #expect(lesson.answered && lesson.position == lesson.end && lesson.frame != nil)
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.end == 0)
        for plan in GeminiTrial.Plan.allCases {
            for goal in GeminiTrial.hops {
                lesson.configure(GeminiTrial(plan: plan, goal: goal))
                #expect(lesson.choice == nil && lesson.end == 0)
                let answer = plan == .follow ? 1 : plan == .reset ? 0 : 2
                lesson.predict((answer + 1) % 3)
                #expect(!lesson.answered && lesson.end > 0)
                lesson.predict(answer)
                #expect(lesson.answered)
                #expect(lesson.frame?.moment == (plan == .fixed ? .stop : .land))
            }
        }
        #expect(lesson.previous?.contains("MOV at 702") == true && lesson.frame?.landing == 2)
        lesson.seek(-3)
        #expect(lesson.position == 0)
        lesson.back()
        #expect(lesson.stage == .repair && lesson.frame?.stored == 100 && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .address && lesson.trial == GeminiTrial())
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["GEMINI_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["GEMINI_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var traces = [String: [GeminiTrial.Frame]]()
        for plan in GeminiTrial.Plan.allCases {
            for goal in GeminiTrial.hops {
                traces["\(plan.rawValue)-\(goal)"] = try GeminiTrial(plan: plan, goal: goal).run().frames
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in GeminiLesson.Stage.allCases {
            let lesson = GeminiLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(GeminiTrial(goal: 8))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = GeminiLessonView(lesson: lesson).frame(width: 810, height: 590)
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
