import AppKit
import CoreWarKit
import SwiftUI
import Testing
@testable import CoreWarUI

struct BitLessonTests {
    @Test func aSingleDigitChangesTheMatch() throws {
        let fixed = BitTrial(rule: .fixed)
        let flip = BitTrial()
        let sources = try fixed.programs()
        #expect(sources.first == Library.entry("impring")?.source)
        let changed = sources[1].replacingOccurrences(of: "STP.AB #0,", with: "STP.AB #1,")
        let alternate = try flip.programs()
        #expect(changed == alternate[1])
        let a = try fixed.run()
        let b = try flip.run()
        #expect(a.map(\.win) == [true, false, true, false])
        #expect(a[1].events == ["Turn 7 · One Bit writes DAT", "Turn 7 · Ring writes MOV", "Turn 8 · Ring reads MOV"])
        #expect(b[1].events == ["Turn 7 · Ring writes MOV", "Turn 8 · One Bit writes DAT", "Turn 8 · Ring reads DAT"])
        #expect(b.map(\.shot) == [7, 8, 7, 8])
        #expect(b.map(\.saved) == [1, 0, 1, 0])
        #expect(b.allSatisfy { $0.win })
        let shifted = try BitTrial(base: 8).run()
        #expect(shifted.allSatisfy { !$0.win && !$0.early && $0.last == 13 })
    }

    @Test func allThirtyMatches() throws {
        var count = 0
        var wins = [Int]()
        for (offset, target) in BitTrial.targets.enumerated() {
            for rule in BitTrial.Rule.allCases {
                for base in BitTrial.bases {
                    let trial = BitTrial(target: target, base: base, rule: rule)
                    let match = try trial.run { _ in count += 1 }
                    #expect(match.count == 4)
                    for (i, round) in match.enumerated() {
                        let bit = rule == .flip ? i % 2 : 0
                        let winningTurn = 7 + offset + i % 2
                        let shot = base + bit
                        #expect(round.first == (i % 2 == 0 ? "Ring" : "One Bit"))
                        #expect(round.bit == bit && round.shot == shot)
                        #expect(round.saved == (rule == .flip ? 1 - bit : 0))
                        #expect(round.win == (shot == winningTurn))
                        #expect(round.early == (shot < winningTurn))
                        #expect(round.last == (round.win ? (target == 5 ? 11 : 12) : 13))
                    }
                    wins.append(match.filter(\.win).count)
                }
            }
        }
        #expect(count == 3044)
        #expect(wins.filter { $0 == 4 }.count == 3)
        #expect(wins.filter { $0 == 2 }.count == 6)
        #expect(wins.filter { $0 == 0 }.count == 21)
        #expect(throws: BitTrial.TraceError.self) { try BitTrial(target: 40).run() }
        #expect(throws: BitTrial.TraceError.self) { try BitTrial(base: 5).run() }
    }

    @Test @MainActor func replayAndFreshMatch() {
        let lesson = BitLesson()
        for (i, answer) in [1, 1, 2, 0, 0].enumerated() {
            lesson.predict((answer + 1) % 3)
            lesson.advance()
            lesson.seek(9)
            #expect(!lesson.answered && lesson.number == [1, 2, 1, 2, 0][i])
            lesson.predict(answer)
            #expect(lesson.answered && lesson.number == [2, 4, 2, 4, 4][i])
            lesson.advance()
        }
        #expect(lesson.stage == .lab && lesson.current == nil)
        lesson.predict(0)
        #expect(!lesson.answered && lesson.number == 4 && lesson.current?.win == true)
        lesson.seek(1)
        #expect(lesson.current?.bit == 0)
        lesson.configure(BitTrial(target: 5, base: 8))
        #expect(lesson.choice == nil && lesson.previous == "Flip · Cell 58 · Base 7 · 4 wins")
        lesson.predict(2)
        #expect(lesson.answered && lesson.current?.last == 11)
        lesson.configure(BitTrial(target: 5, base: 8, rule: .fixed))
        lesson.predict(1)
        #expect(lesson.answered && lesson.wins == 2)
        lesson.back()
        #expect(lesson.stage == .offset && lesson.previous == nil)
        lesson.restart()
        #expect(lesson.stage == .swap && lesson.number == 1 && lesson.choice == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIT_CAPTURES"] != nil))
    @MainActor func renderCourse() async throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["BIT_CAPTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var traces = [String: [BitTrial.Round]]()
        for target in BitTrial.targets {
            for rule in BitTrial.Rule.allCases {
                for base in BitTrial.bases {
                    let trial = BitTrial(target: target, base: base, rule: rule)
                    traces["\(target)-\(rule.rawValue)-\(base)"] = try trial.run()
                }
            }
        }
        try JSONEncoder().encode(traces).write(to: folder.appendingPathComponent("traces.json"))
        for stage in BitLesson.Stage.allCases {
            let lesson = BitLesson()
            for _ in 0..<stage.rawValue { lesson.predict(lesson.correct); lesson.advance() }
            if stage == .lab {
                lesson.predict(1)
                lesson.configure(BitTrial(target: 32, base: 9))
            }
            lesson.predict(lesson.correct)
            let dark = stage.rawValue.isMultiple(of: 2)
            let frame = NSRect(x: 0, y: 0, width: 810, height: 590)
            let view = BitLessonView(lesson: lesson).frame(width: 810, height: 590)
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
