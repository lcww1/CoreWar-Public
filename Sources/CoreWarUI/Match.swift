import Foundation
import CoreWarKit

public struct MatchState: Sendable {
    fileprivate let id = UUID()
    public let totalRounds: Int
    public let masterSeed: UInt64
    public let placementMode: PlacementMode
    public let assembled: [AssembledWarrior]
    public let sources: [String]
    public fileprivate(set) var results: [MatchRoundResult] = []
    public fileprivate(set) var isRunning = true
    public fileprivate(set) var wins: [Int]
    public fileprivate(set) var ties = 0

    init(totalRounds: Int, masterSeed: UInt64, placementMode: PlacementMode,
         assembled: [AssembledWarrior], sources: [String]) {
        self.totalRounds = totalRounds
        self.masterSeed = masterSeed
        self.placementMode = placementMode
        self.assembled = assembled
        self.sources = sources
        wins = Array(repeating: 0, count: assembled.count)
    }

    fileprivate mutating func record(_ result: MatchRoundResult) {
        results.append(result)
        if result.outcome.survivors.count == 1 {
            wins[result.outcome.survivors[0]] += 1
        } else {
            ties += 1
        }
    }
}

/// A dedicated actor keeps long rounds off the main actor. Cancellation
/// propagates to the synchronous runner through the calling task.
private actor MatchWorker {
    private var runner: MatchRunner

    init(_ runner: MatchRunner) { self.runner = runner }

    func next() throws -> MatchRoundResult { try runner.nextRound() }
}

/// The sandbox can keep showing a round after another match replaces the
/// scoreboard. Keep that round's assembly context until the next load.
struct MatchReplay {
    let matchID: UUID
    let round: Int
    let rounds: Int
}

extension BattleSession {
    public var isMatchRunning: Bool { match?.isRunning == true }
    var replayIsFromPreviousMatch: Bool {
        guard let replay else { return false }
        return replay.matchID != match?.id
    }

    public func runMatch() {
        guard !isMatchRunning else { return }
        pause()
        loadError = nil
        guard slots.count >= 2 else {
            loadError = "A match needs at least two warriors."
            return
        }
        let rounds = min(max(matchRounds, 1), 1_000)
        var assembled: [AssembledWarrior] = []
        for slot in slots {
            let result = Assembler.assemble(
                slot.source, config: config, warriorCount: slots.count, rounds: rounds)
            guard let warrior = result.warrior else {
                let message = result.errors.first?.message ?? "assembly failed"
                loadError = "\(slot.displayName) in a \(rounds)-round match: \(message)"
                return
            }
            assembled.append(warrior)
        }
        let state = MatchState(totalRounds: rounds, masterSeed: seed, placementMode: placementMode,
                               assembled: assembled, sources: slots.map(\.source))
        let worker = MatchWorker(MatchRunner(warriors: assembled, config: config,
                                             seed: seed, mode: placementMode))
        match = state
        let id = state.id
        matchTask = Task { [weak self] in
            defer {
                if self?.match?.id == id {
                    self?.match?.isRunning = false
                    self?.matchTask = nil
                }
            }
            for index in 0..<rounds {
                do {
                    let result = try await worker.next()
                    guard !Task.isCancelled, self?.match?.id == id else { return }
                    self?.match?.record(result)
                } catch {
                    guard !Task.isCancelled, self?.match?.id == id else { return }
                    self?.loadError = "Match stopped. Placement failed in round \(index + 1)."
                    return
                }
            }
        }
    }

    public func cancelMatch() {
        matchTask?.cancel()
        matchTask = nil
        match?.isRunning = false
    }

    func discardMatch() {
        cancelMatch()
        match = nil
    }

    /// Restore the recorded rules, addresses and incoming P-space together.
    /// Never replace edited buffers with the frozen sources or advance the master seed.
    public func replayRound(_ result: MatchRoundResult) {
        guard let match, match.results.indices.contains(result.id),
              match.results[result.id] == result, slots.count == match.assembled.count else { return }
        cancelRun()
        loadError = nil
        separationWarning = nil
        editorReveal = nil
        postMortem = nil
        config = result.config
        placementMode = match.placementMode
        for index in slots.indices {
            let warrior = match.assembled[index]
            slots[index].loadedName = warrior.metadata.name
            slots[index].assembled = warrior
            slots[index].loadedSource = match.sources[index]
        }
        // Current buffers may differ from the frozen code, and the previous
        // sandbox may have used different rules. Keep one-round diagnostics
        // consistent with the next Reset.
        validateBuffers()
        installBattle(loaded: result.warriors, pspaces: result.pspacesBefore,
                      startingSlot: result.startingSlot)
        replay = MatchReplay(matchID: match.id, round: result.id + 1, rounds: match.totalRounds)
    }
}
