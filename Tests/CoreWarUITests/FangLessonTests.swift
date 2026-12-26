import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct FangLessonTests {
    @Test func libraryTrapAndOwnership() throws {
        let trial = FangTrial()
        let source = try trial.programs()
        #expect(source[0] == Library.entry("fang")?.source && source[1] == Library.entry("imp")?.source)
        let frames = try trial.run().frames
        #expect(frames[3].fang.write == 18 && frames[3].cells[2] == "JMP")
        #expect(frames[5].pointer == 29 && frames[7].queue == [29])
        #expect(frames[7].cells[2] == "MOV")
        #expect(frames[8].fang.write == 29 && frames[8].imp.instruction == "JMP.B $-28, #0")
        #expect(frames[8].queue == [1] && frames[8].cells[2] == "JMP")
        #expect(frames[9].imp.instruction == "SPL.B $0, #0" && frames[9].queue == [2, 1])
        #expect(frames[10].fang.pc == 2 && frames[10].imp.pc == 2)
        #expect(frames[10].pointer == 51 && frames[10].queue == [1, 3])
        #expect(frames[11].queue == [3, 2, 1])
        #expect(frames[12].imp.write == 7 && frames[13].fang.write == 51)
        #expect(frames[13].fang.effect == "Writes JMP 1 at 51.")
    }

    @Test func oneCellEitherSide() throws {
        let behind = try FangTrial(start: 20).run()
        let ahead = try FangTrial(start: 22).run()
        #expect(behind.result == .erase && behind.reveal == 10)
        #expect(behind.frames[8].fang.write == 29 && behind.frames[8].imp.write == 29)
        #expect(behind.frames[8].cells[2] == "MOV" && behind.frames[9].imp.pc == 29)
        #expect(ahead.result == .past && ahead.reveal == 9)
        #expect(ahead.frames[8].imp.pc == 30 && ahead.frames[8].cells[2] == "JMP")
    }

    @Test func allPlacementsAndLaterErasure() throws {
        for stride in FangTrial.strides {
            for start in FangTrial.starts {
                let run = try FangTrial(stride: stride, start: start).run()
                let target = 7 + 2 * stride
                let delta = target - (start + 8)
                let expected: FangTrial.Result = delta == 0 ? .trap : delta > 0 ? .erase : .past
                #expect(run.result == expected)
                #expect(run.frames.count == 14 && run.frames[8].fang.write == target)
                #expect(run.frames[8].imp.pc == start + 8)
                #expect(run.frames[8...].allSatisfy { $0.aim == target })
                #expect(run.frames.last?.queue.count == (expected == .trap ? 3 : 1))
                #expect(run.outcome.reason == .cycleLimit && run.outcome.survivors == [0, 1])
                if delta > 0 {
                    #expect(run.reveal == 9 + delta)
                    #expect(run.frames[run.reveal - 2].imp.write == target)
                    #expect(run.frames[run.reveal - 1].imp.pc == target)
                }
            }
        }
        #expect(throws: FangTrial.TraceError.self) { try FangTrial(stride: 10).run() }
    }

    @MainActor @Test func predictionsReplayAndRestart() {
        let lesson = FangLesson()
        for answer in [2, 0, 1, 1, 0] {
            lesson.predict(answer == 0 ? 1 : 0)
            lesson.advance()
            lesson.seek(100)
            #expect(!lesson.answered && lesson.turn == lesson.stage.opening)
            lesson.predict(answer)
            #expect(lesson.answered)
            if lesson.stage == .pit {
                #expect(lesson.turn == 10 && lesson.frame?.queue == [2, 1])
                lesson.seek(11)
                #expect(lesson.frame?.pointer == 51)
            }
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.end == 8)
        lesson.predict(0)
        #expect(!lesson.answered && lesson.turn == 10 && lesson.end == 14)
        lesson.configure(FangTrial(stride: 13, start: 20))
        #expect(lesson.previous?.contains("Trap") == true && lesson.choice == nil)
        lesson.predict(0)
        #expect(lesson.answered && lesson.turn == 14)
        lesson.seek(-2)
        #expect(lesson.turn == 1)
        lesson.back()
        #expect(lesson.stage == .erase && lesson.trial.start == 20 && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .aim && lesson.turn == 4 && lesson.trial == FangTrial())
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FANG_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["FANG_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var traces = [String: [FangTrial.Frame]]()
        for stride in FangTrial.strides {
            for start in FangTrial.starts {
                traces["\(stride)-\(start)"] = try FangTrial(stride: stride, start: start).run().frames
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in FangLesson.Stage.allCases {
            let lesson = FangLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(FangTrial(stride: 13, start: 20))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = FangLessonView(lesson: lesson).frame(width: 810, height: 590)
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
