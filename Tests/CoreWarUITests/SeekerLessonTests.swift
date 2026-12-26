import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct SeekerLessonTests {
    @Test func libraryCodeAndEarlierWorkspace() throws {
        let source = try #require(Library.entry("seeker")?.source)
        let config = SeekerTrial.config
        let example = try Assembler.assembleOrThrow(source, config: config)
        let programs = try SeekerTrial().programs().map { try Assembler.assembleOrThrow($0, config: config) }
        #expect(example.orgOffset == 1 && example.code == programs[0].code)
        #expect(programs[0].orgOffset == 1 && programs[0].code[0].bValue == 12)
        #expect(programs[1].orgOffset == 3 && programs[1].code.count == 14)
        let old = """
        ;strategy Scan every STEPth cell; anything with a non-zero b-field
        ;strategy is alive, so bomb it. Faster coverage than blind bombing —
        ;strategy but the scan can find my own code too. Real scanners
        ;strategy add self-avoidance; feel free to try.
        """
        let range = try #require(source.range(of: #";strategy[\s\S]+?(?=\nSTEP)"#, options: .regularExpression))
        let earlier = source.replacingCharacters(in: range, with: old)
            .replacingOccurrences(of: "; B zero? keep scanning", with: "; empty (b-field zero)? keep scanning")
        #expect(Library.isBuiltIn(earlier))
        #expect(!Library.isBuiltIn(earlier + "\n; my change"))

        var engine = Engine(config: config, warriors: try Loader.place(programs, config: config, addresses: [0, 31]))
        var jumps = [Int]()
        while let step = engine.step() {
            if step.warrior == 1 && step.pc == 40 && step.instruction.opcode == .jmp { jumps.append(step.cycle + 1) }
        }
        #expect(jumps.prefix(2) == [7, 12])
        #expect(engine.outcome?.reason == .cycleLimit && engine.outcome?.survivors == [0, 1])
    }

    @Test func readBeforeWriteAndSameTurnExecution() throws {
        let first = try SeekerTrial().run()
        #expect(first.checks.prefix(5).map(\.cell) == [19, 26, 33, 40, 47])
        #expect(first.checks.prefix(5).map(\.turn) == [2, 4, 6, 10, 12])
        #expect(first.checks.prefix(5).map(\.b) == [0, 0, 561, 0, 0])
        #expect(first.checks.prefix(5).map(\.opcode) == ["DAT", "DAT", "DAT", "JMP", "DAT"])
        #expect(first.checks.compactMap(\.write) == [7])
        #expect(first.split && first.turn == 73 && first.cell == 596)
        let shifted = try SeekerTrial(base: 32).run()
        let last = try #require(shifted.checks.last)
        #expect(last.opcode == "SEQ" && last.b == 792 && last.cell == 40 && last.turn == 10)
        #expect(last.write == 11 && !shifted.split && shifted.cell == last.cell && shifted.turn == 11)
        let slower = try SeekerTrial(stride: 5).run()
        #expect(slower.checks.map(\.cell) == [17, 22, 27, 32, 37])
        #expect(slower.checks.compactMap(\.write) == [9, 13])
        #expect(slower.cell == 37 && slower.turn == 14)
        let hidden = try SeekerTrial(stride: 11, base: 34).run()
        #expect(hidden.checks[2].opcode == "SPL" && hidden.firstFlag == "No flags" && hidden.split)
    }

    @Test func allPlacements() throws {
        let turns = [[16, 15, 14, 13, 73, 16, 15], [73, 72, 73, 11, 15, 9, 13], [8, 73, 73, 73, 28, 73, 72]]
        for (i, stride) in SeekerTrial.strides.enumerated() {
            for (j, base) in SeekerTrial.bases.enumerated() {
                let run = try SeekerTrial(stride: stride, base: base).run()
                #expect(run.turn == turns[i][j] && run.split == (run.turn == 73))
                var turn = 2
                for (index, read) in run.checks.enumerated() {
                    #expect(read.cell == 12 + stride * (index + 1) && read.turn == turn)
                    #expect(read.write == (read.b == 0 ? nil : turn + 1))
                    turn += read.b == 0 ? 2 : 4
                }
                #expect(turn > run.turn)
            }
        }
    }

    @Test @MainActor func navigationAndPrediction() {
        let lesson = SeekerLesson()
        lesson.seek(500)
        #expect(lesson.check == nil)
        for answer in [2, 1, 2, 0, 0] {
            lesson.predict(answer == 0 ? 1 : 0)
            lesson.advance()
            #expect(!lesson.answered && lesson.position == lesson.stage.opening)
            lesson.predict(answer)
            #expect(lesson.answered && lesson.position == lesson.end)
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.end == 0)
        lesson.predict(0)
        #expect(!lesson.answered && lesson.check?.cell == 47)
        lesson.configure(SeekerTrial(stride: 11, base: 34))
        #expect(lesson.previous?.contains("split") == true && lesson.choice == nil)
        lesson.predict(1)
        #expect(lesson.answered && lesson.check?.opcode == "SPL")
        lesson.seek(500)
        #expect(lesson.position == 36 && lesson.window.contains(408) && lesson.check?.cell == 408)
        lesson.seek(-1)
        #expect(lesson.check == nil)
        lesson.back()
        #expect(lesson.stage == .speed && lesson.trial.stride == 5 && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .start && lesson.trial == SeekerTrial() && lesson.position == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SEEKER_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SEEKER_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let traces = try SeekerTrial.strides.flatMap { stride in
            try SeekerTrial.bases.map { try SeekerTrial(stride: stride, base: $0).run() }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        try encoder.encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in SeekerLesson.Stage.allCases {
            let lesson = SeekerLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(SeekerTrial(stride: 11, base: 34))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = SeekerLessonView(lesson: lesson).frame(width: 810, height: 590)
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
