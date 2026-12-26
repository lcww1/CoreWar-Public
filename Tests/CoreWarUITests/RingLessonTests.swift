import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct RingLessonTests {
    @Test func libraryLaunchAndMovingQueue() throws {
        let trial = RingTrial()
        let sources = try trial.programs()
        #expect(sources[0] == Library.entry("impring")?.source)
        let frames = try trial.run().frames
        #expect(frames.map(\.pc) == [0, 1, 2, 3, 57, 4, 31, 58, 5, 32, 59, 6, 33])
        #expect(frames[3].queue == [57, 4, 31])
        #expect(frames[3].cells == ["MOV", "JMP", "MOV"])
        #expect(frames[4].write == 4 && frames[4].queue == [4, 31, 58])
        #expect(frames[4].cells == ["MOV", "MOV", "DAT"])
        #expect(frames[5].queue == [31, 58, 5] && frames[5].write == 31)
        #expect(frames[6].queue == [58, 5, 32] && frames[6].write == 58)
        #expect(frames[7].opcode == "MOV")
        #expect(frames[9].queue == [59, 6, 33])
        #expect(frames[12].queue == [60, 7, 34])
    }

    @Test func oneExtraCellBreaksTheRing() throws {
        let frames = try RingTrial(size: 81).run().frames
        #expect(frames[3].queue == [58, 4, 31])
        #expect(frames[6].write == 58 && frames[6].queue.first == 59)
        #expect(frames[6].cells.first == "DAT")
        #expect(frames.filter { $0.opcode == "DAT" }.map(\.pc) == [59, 6, 33])
        #expect(frames[7].queue == [5, 32])
        #expect(frames[10].queue == [33])
        #expect(frames[11].queue.isEmpty)
    }

    @Test func allSizesAndSpacings() throws {
        for size in RingTrial.sizes {
            for spacing in RingTrial.spacings {
                let trial = RingTrial(size: size, spacing: spacing)
                let run = try trial.run()
                let delta = 3 * spacing - size - 1
                let expected: RingTrial.Result = delta == 0 ? .exact : delta < 0 ? .short : .long
                #expect(run.result == expected)
                #expect(run.explanation.contains("3 × \(spacing) = \(3 * spacing). Aim for \(size) + 1."))
                #expect(run.frames.count == (delta == 0 ? 13 : 12))
                #expect(run.frames[6].write == 4 + 2 * spacing)
                #expect(run.frames[6].queue.first == 5 + size - spacing)
                #expect(run.frames.last?.queue.count == (delta == 0 ? 3 : 0))
                #expect(run.outcome.reason == (delta == 0 ? .cycleLimit : .lastStanding))
                #expect(run.outcome.survivors == (delta == 0 ? [0, 1] : [1]))
            }
        }
        #expect(throws: RingTrial.TraceError.self) { try RingTrial(size: 76).run() }
        #expect(throws: RingTrial.TraceError.self) { try RingTrial(spacing: 29).run() }
    }

    @Test @MainActor func predictionsAndTrialChanges() {
        let lesson = RingLesson()
        for (index, answer) in [1, 0, 2, 1, 0].enumerated() {
            lesson.predict((answer + 1) % 3)
            lesson.advance()
            lesson.seek(100)
            #expect(!lesson.answered && lesson.turn == [4, 5, 6, 7, 6][index])
            lesson.predict(answer)
            #expect(lesson.answered && lesson.turn == [5, 6, 7, 10, 8][index])
            lesson.seek(100)
            #expect(lesson.turn == [5, 6, 8, 10, 12][index])
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.end == 6)
        lesson.predict(0)
        #expect(!lesson.answered && lesson.end == 13)
        lesson.configure(RingTrial(size: 77, spacing: 28))
        #expect(lesson.previous?.contains("Exact") == true && lesson.choice == nil)
        lesson.predict(2)
        #expect(lesson.answered && lesson.turn == 7 && lesson.end == 12)
        lesson.seek(0)
        #expect(lesson.turn == 1)
        lesson.back()
        #expect(lesson.trial.size == 81 && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .wrap && lesson.turn == 4 && lesson.trial == RingTrial())
    }

    @Test @MainActor func immediatePredictionsAfterSizeChanges() {
        let lesson = RingLesson()
        for _ in 0..<5 { lesson.predict(lesson.correct); lesson.advance() }
        lesson.predict(1)
        for size in [79, 80, 81, 82, 83, 82, 81, 80, 79, 78, 77] {
            lesson.configure(RingTrial(size: size))
            #expect(lesson.turn == 6 && lesson.choice == nil)
            lesson.predict(size < 80 ? 2 : size == 80 ? 1 : 0)
            #expect(lesson.answered && lesson.turn == 7)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["RING_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["RING_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var traces = [String: [RingTrial.Frame]]()
        for spacing in RingTrial.spacings {
            for size in RingTrial.sizes {
                traces["\(size)-\(spacing)"] = try RingTrial(size: size, spacing: spacing).run().frames
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in RingLesson.Stage.allCases {
            let lesson = RingLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(RingTrial(size: 83, spacing: 26))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = RingLessonView(lesson: lesson).frame(width: 810, height: 590)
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
