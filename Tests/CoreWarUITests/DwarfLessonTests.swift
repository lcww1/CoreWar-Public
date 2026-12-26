import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct DwarfLessonTests {
    @Test func ringPeriodAndWrap() {
        for stride in 1...10 {
            let ring = MarkingRing(stride: stride)
            let trace = ring.path(through: 20)
            #expect(trace.last == 0)
            #expect(Set(trace.dropLast()).count == ring.count)
            #expect(Set(trace) == Set((0..<20).map { $0 * stride % 20 }))
            #expect(ring.path(through: -1) == [0])
        }
        #expect(MarkingRing(stride: 4).path(through: 5) == [0,4,8,12,16,0])
        #expect(MarkingRing(stride: 3).count == 20)
        #expect(MarkingRing(stride: 5).count == 4)
    }

    @Test func comparePredictionsWithEngine() async throws {
        for stride in DwarfRace.Stride.allCases {
            for start in DwarfRace.starts {
                let trial = DwarfRace(stride, start: start)
                let pass = trial.drop(trial.crossing)
                #expect(trial.drop(trial.crossing - 1).gap > 0)
                #expect(pass.gap == (trial.hits ? 0 : -1))
                let result = try await trial.simulate()
                #expect(result.cycle == (trial.hits ? pass.cycle : 80_000))
                #expect(result.survivors == (trial.hits ? [0] : [0,1]))
                #expect(trial.hits == (stride == .four || start.isMultiple(of: 2)))
            }
        }
    }

    // Check actual writes and the next instruction, including both sides of a near miss.
    @Test func inspectTheTurningPoint() throws {
        for (stride, start, k, cell, imp, cycle) in [
            (4,4291,872,6908,6908,2617), (5,4291,435,5596,5597,1306),
            (5,4291,436,5601,5600,1309), (5,4292,436,5601,5601,1309)
        ] {
            let trial = DwarfRace(stride == 4 ? .four : .five, start: start)
            let predicted = trial.drop(k)
            #expect(predicted.target == cell && predicted.imp == imp && predicted.cycle == cycle)
            let dwarf = Scenarios.dwarfSource.replacingOccurrences(of: "#4,", with: "#\(stride),")
            let pair = try [dwarf, Scenarios.impSource].map {
                try Assembler.assembleOrThrow($0, config: .standard, warriorCount: 2)
            }
            var engine = Engine(config: .standard, warriors: try Loader.place(pair, config: .standard, addresses: [3413, start]))
            for _ in 0..<(2 * cycle) { _ = engine.step() }
            let write = engine.step()
            let drop = try #require(write)
            #expect(drop.cycle == cycle && drop.warrior == 0)
            #expect(drop.events.contains {
                if case let .coreWrite(address, _, after, .moveDest) = $0 {
                    return address == cell && after.opcode == .dat
                }
                return false
            })
            let read = engine.step()
            let next = try #require(read)
            #expect(next.pc == imp && next.warrior == 1)
            #expect(next.instruction.opcode == (cell == imp ? .dat : .mov))
        }
    }

    @Test(.timeLimit(.minutes(2))) @MainActor func backRetryRunAndRestart() async throws {
        let lesson = DwarfLesson()
        lesson.advance()
        lesson.predict(0)
        #expect(!lesson.answered && lesson.feedback != nil)
        for answer in [1,0,2,1,1] {
            lesson.predict(answer)
            #expect(lesson.answered)
            lesson.advance()
            #expect(lesson.choice == nil)
        }
        #expect(lesson.stage == .lab)
        lesson.predict(0)
        #expect(lesson.running)
        lesson.configure(DwarfRace(.five, start: 4292))
        #expect(!lesson.running && lesson.result == nil)
        lesson.predict(0)
        // Rendering the course can hold the main actor across several turns of the
        // event loop. Let the test timeout cancel the wait instead of reading a partial result.
        while lesson.running { try await Task.sleep(for: .milliseconds(10)) }
        #expect(lesson.result?.contains("5601") == true)
        #expect(lesson.previousTrial == nil)
        lesson.configure(DwarfRace(.five, start: 4293))
        #expect(lesson.previousTrial == DwarfRace(.five, start: 4292))
        lesson.configure(DwarfRace(.four, start: 4293))
        #expect(lesson.previousTrial == DwarfRace(.five, start: 4292))
        lesson.back()
        #expect(lesson.previousTrial == nil)
        #expect(lesson.stage == .shift && lesson.race.start == 4292)
        lesson.predict(1)
        lesson.advance()
        lesson.predict(1)
        lesson.restart()
        await Task.yield()
        #expect(lesson.result == nil && !lesson.running && lesson.stage == .ring)
        #expect(lesson.mark == 2 && lesson.choice == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["DWARF_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["DWARF_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for stage in DwarfLesson.Stage.allCases {
            let lesson = DwarfLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correctIndex); lesson.advance() }
            if stage != .lab { lesson.predict(lesson.correctIndex) }
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = DwarfLessonView(lesson: lesson).frame(width: 810, height: 590)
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
