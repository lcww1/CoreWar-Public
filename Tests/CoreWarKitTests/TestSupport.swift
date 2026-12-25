import Testing
@testable import CoreWarKit

/// Shared test configuration: small core, short rounds, generous processes.
let testConfig = BattleConfig(
    coreSize: 800, maxCycles: 100, maxProcesses: 800,
    maxLength: 100, minSeparation: 1
)

func assembleWarrior(
    _ source: String,
    config: BattleConfig = testConfig,
    dialect: Dialect? = nil
) throws -> AssembledWarrior {
    try Assembler.assembleOrThrow(source, config: config, dialect: dialect)
}

/// Build an engine from (source, loadAddress) pairs with explicit placement.
func makeEngine(
    _ warriors: [(source: String, address: Int)],
    config: BattleConfig = testConfig,
    dialect: Dialect? = nil
) throws -> Engine {
    let assembled = try warriors.map {
        try Assembler.assembleOrThrow($0.source, config: config, dialect: dialect)
    }
    let loaded = try Loader.place(
        assembled, config: config, addresses: warriors.map(\.address))
    return Engine(config: config, warriors: loaded)
}

struct SteppingError: Error {
    let message = "engine.step() returned nil (round already ended)"
}

/// `#require` can't invoke mutating members inline; this is the equivalent.
func stepRequired(_ engine: inout Engine) throws -> StepRecord {
    guard let record = engine.step() else { throw SteppingError() }
    return record
}

func inst(
    _ opcode: Opcode, _ modifier: Modifier,
    _ aMode: AddressMode, _ aValue: Int,
    _ bMode: AddressMode, _ bValue: Int
) -> Instruction {
    Instruction(opcode, modifier, aMode, aValue, bMode, bValue)
}

/// Deterministic random instruction soup for property tests.
func randomInstruction(_ rng: inout SplitMix64, coreSize: Int) -> Instruction {
    Instruction(
        Opcode.allCases[rng.next(below: Opcode.allCases.count)],
        Modifier.allCases[rng.next(below: Modifier.allCases.count)],
        AddressMode.allCases[rng.next(below: AddressMode.allCases.count)],
        rng.next(below: coreSize),
        AddressMode.allCases[rng.next(below: AddressMode.allCases.count)],
        rng.next(below: coreSize))
}

func randomWarrior(_ rng: inout SplitMix64, length: Int, coreSize: Int) -> AssembledWarrior {
    AssembledWarrior(
        code: (0..<length).map { _ in randomInstruction(&rng, coreSize: coreSize) },
        orgOffset: 0)
}

let impSource = """
;name Imp
        MOV 0, 1
"""

let dwarfSource = """
;name Dwarf
        ORG start
start   ADD.AB  #4, $3
        MOV.I   $2, @2
        JMP     $-2
        DAT     #0, #0
"""
