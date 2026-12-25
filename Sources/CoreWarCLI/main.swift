/// Headless CLI per engine-spec §11: the regression/conformance harness and a
/// quick way to run fights from the terminal.
///
///   corewar fight <warrior.red> [<warrior.red> ...] [options]
///   corewar asm <warrior.red> [options]
///
/// Options:
///   --core N --cycles N --processes N --length N --separation N
///   --pspace            allow LDP/STP (P-space)
///   --dialect88         assemble all warriors under ICWS'88 rules (overrides
///                       `;redcode-…` headers; without it, dialect is per file)
///   --dialect84         assemble all warriors under Dewdney's 1984 book
///                       dialect (CMP skips on unequal; DJZ/JMG available)
///   --seed N            match master seed (default 1)
///   --round-seed N      raw sandbox placement seed for one round
///   --canonical         pMARS placement convention: warrior 1 at address 0
///   --rounds N          number of rounds (default 1)
///   --place a,b,...     explicit load addresses (overrides seed)
///   --trace             print every executed instruction
///   --quiet             totals only

import CoreWarKit
import Foundation

struct CLIError: Error {
    let message: String
}

func parseIntOption(_ name: String, _ value: String?) throws -> Int {
    guard let value, let n = Int(value) else {
        throw CLIError(message: "option \(name) requires an integer value")
    }
    return n
}

struct Options {
    var files: [String] = []
    var config = BattleConfig()
    /// nil = header-driven per warrior (`;redcode-88`); --dialect88 forces '88.
    var dialect: Dialect? = nil
    var seed: UInt64 = 1
    var roundSeed: UInt64?
    var placementMode: PlacementMode = .random
    var rounds = 1
    var placements: [Int]? = nil
    var trace = false
    var quiet = false
}

func parseOptions(_ args: [String]) throws -> Options {
    var options = Options()
    var i = 0
    func nextValue(_ name: String) throws -> String {
        i += 1
        guard i < args.count else { throw CLIError(message: "option \(name) requires a value") }
        return args[i]
    }
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--core": options.config.coreSize = try parseIntOption(arg, try nextValue(arg))
        case "--cycles": options.config.maxCycles = try parseIntOption(arg, try nextValue(arg))
        case "--processes": options.config.maxProcesses = try parseIntOption(arg, try nextValue(arg))
        case "--length": options.config.maxLength = try parseIntOption(arg, try nextValue(arg))
        case "--separation": options.config.minSeparation = try parseIntOption(arg, try nextValue(arg))
        case "--pspace": options.config.pspaceEnabled = true
        case "--dialect88": options.dialect = .icws88
        case "--dialect84": options.dialect = .dewdney84
        case "--seed", "--round-seed":
            guard let seed = UInt64(try nextValue(arg)) else {
                throw CLIError(message: "\(arg) requires a non-negative integer")
            }
            if arg == "--seed" { options.seed = seed } else { options.roundSeed = seed }
        case "--canonical": options.placementMode = .canonical
        case "--rounds": options.rounds = try parseIntOption(arg, try nextValue(arg))
        case "--place":
            let parts = try nextValue(arg).split(separator: ",", omittingEmptySubsequences: false)
            options.placements = try parts.map {
                guard let n = Int($0.trimmingCharacters(in: .whitespaces)) else {
                    throw CLIError(message: "--place requires comma-separated integers")
                }
                return n
            }
        case "--trace": options.trace = true
        case "--quiet": options.quiet = true
        default:
            if arg.hasPrefix("--") {
                throw CLIError(message: "unknown option \(arg)")
            }
            options.files.append(arg)
        }
        i += 1
    }
    let config = options.config
    guard (1...1_000_000).contains(config.coreSize),
          (1...1_000_000).contains(config.maxProcesses) else {
        throw CLIError(message: "--core and --processes must be between 1 and 1000000")
    }
    guard config.maxLength > 0, config.maxCycles > 0, config.minSeparation >= 0,
          options.rounds > 0 else {
        throw CLIError(message: "length, cycles and rounds must be positive and separation non-negative")
    }
    if options.roundSeed != nil && (options.rounds != 1 || options.placements != nil || args.contains("--seed")) {
        throw CLIError(message: "--round-seed is for one round without --seed or --place")
    }
    return options
}

func loadSources(_ files: [String]) throws -> [(name: String, source: String)] {
    try files.map { path in
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
            throw CLIError(message: "cannot read \(path)")
        }
        return ((path as NSString).lastPathComponent, source)
    }
}

func assembleAll(_ options: Options) throws -> [AssembledWarrior] {
    let sources = try loadSources(options.files)
    var warriors: [AssembledWarrior] = []
    var hadErrors = false
    for (name, source) in sources {
        let result = Assembler.assemble(
            source, config: options.config, dialect: options.dialect,
            warriorCount: sources.count, rounds: options.rounds)
        for diag in result.diagnostics {
            FileHandle.standardError.write(
                "\(name):\(diag.line): \(diag.severity.rawValue): \(diag.message)\n".data(using: .utf8)!)
        }
        if let warrior = result.warrior {
            warriors.append(warrior)
        } else {
            hadErrors = true
        }
    }
    guard !hadErrors else { throw CLIError(message: "assembly failed") }
    return warriors
}

func warriorLabel(_ warriors: [LoadedWarrior], _ id: WarriorID) -> String {
    "W\(id + 1) \(warriors[id].displayName)"
}

func runFight(_ options: Options) throws {
    guard !options.files.isEmpty else {
        throw CLIError(message: "fight requires at least one warrior file")
    }
    let assembled = try assembleAll(options)
    var runner = MatchRunner(warriors: assembled, config: options.config,
                             seed: options.seed, mode: options.placementMode)
    var wins = Array(repeating: 0, count: assembled.count)
    var ties = 0
    var soloSurvived = 0

    let trace: ((StepRecord) -> Void)? = options.trace ? { record in
        let w = String(format: "W%d", record.warrior + 1)
        let pc = String(format: "%05d", record.pc)
        print("c\(record.cycle) \(w) @\(pc) \(record.instruction)")
    } : nil
    for round in 1...options.rounds {
        let result = try runner.nextRound(addresses: options.placements,
                                          roundSeed: options.roundSeed, trace: trace)
        let loaded = result.warriors
        let outcome = result.outcome

        if !options.quiet {
            let places = loaded.map { String($0.loadAddress) }.joined(separator: ", ")
            let summary: String
            switch (outcome.reason, outcome.survivors.count) {
            case (.lastStanding, 1) where assembled.count > 1:
                summary = "\(warriorLabel(loaded, outcome.survivors[0])) wins (last standing) at cycle \(outcome.cycle)"
            case (.lastStanding, _) where assembled.count == 1:
                summary = "solo warrior died at cycle \(outcome.cycle)"
            case (.cycleLimit, _) where assembled.count == 1:
                summary = "solo warrior survived to the cycle limit (\(outcome.cycle))"
            default:
                let names = outcome.survivors.map { warriorLabel(loaded, $0) }.joined(separator: ", ")
                summary = "tie at cycle limit (\(outcome.cycle)) — survivors: \(names)"
            }
            print("Round \(round): \(summary) — placements [\(places)]")
        }

        if assembled.count == 1 {
            if !outcome.survivors.isEmpty { soloSurvived += 1 }
        } else if outcome.survivors.count == 1 {
            wins[outcome.survivors[0]] += 1
        } else {
            ties += 1
        }
    }

    if assembled.count == 1 {
        print("Total: survived \(soloSurvived)/\(options.rounds) rounds")
    } else {
        let tally = assembled.enumerated().map { index, warrior in
            "\(warrior.metadata.name ?? "W\(index + 1)") \(wins[index])"
        }.joined(separator: " · ")
        print("Total after \(options.rounds) round(s): \(tally) · ties \(ties)")
    }
}

func runAsm(_ options: Options) throws {
    guard options.files.count == 1 else {
        throw CLIError(message: "asm requires exactly one warrior file")
    }
    let assembled = try assembleAll(options)
    print(LoadFile.text(for: assembled[0]), terminator: "")
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    guard let command = arguments.first else {
        throw CLIError(message: "usage: corewar fight|asm <files> [options]")
    }
    let options = try parseOptions(Array(arguments.dropFirst()))
    switch command {
    case "fight": try runFight(options)
    case "asm": try runAsm(options)
    default: throw CLIError(message: "unknown command '\(command)' (expected fight or asm)")
    }
} catch let error as CLIError {
    FileHandle.standardError.write("corewar: \(error.message)\n".data(using: .utf8)!)
    exit(1)
} catch {
    FileHandle.standardError.write("corewar: \(error)\n".data(using: .utf8)!)
    exit(1)
}
