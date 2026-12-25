# Core War Engine Specification

**Reliability update · 24 December 2026** — The starting slot now defines the boundary for each full cycle. DJN tests the separately decremented operand snapshot. The [automated comparison](../Tests/CoreWarUITests/PMARSComparisonTests.swift) checks outcomes against pMARS 0.9.4. The version history below describes earlier implementations. Sections 4, 5 and 11 give the current rules and verification scope.

**Version 0.6 — 2026-08-09.** Adds the **`dewdney84` book dialect** (§6): the May 1984 Scientific American Redcode plus SPL from March 1985, auto-applied by a `;redcode-84` header / CLI `--dialect84`. Two historical engine opcodes join §5.3 — `DJZ` (DJN with the test inverted) and `JMG` (JMN; ">0" read as non-zero) — both ⚠︎UNVERIFIABLE (no pMARS referent; see the §13 note). `CMP` under the '84 dialect assembles to `SNE` (1984 polarity: skip on unequal). Also in 0.6: dialect headers auto-apply per warrior ('88/'84 badges in the UI); load files always emit `;redcode-94`, and '94 assembly accepts DJZ/JMG as a warned superset so those load files round-trip.

**Version 0.5 — 2026-08-08.** The original eleven questions were tested against pMARS 0.9.2 (built from the Debian source archive; probes and golden batteries in §13). Those probes covered a subset of operand aliases and cycle boundaries. Fixes landed in the assembler (NOP defaults `.F`; single-operand forms restricted to DAT/JMP/SPL/NOP; symbols case-sensitive; '88 checks mnemonic-based, SLT unchecked, DAT direct-operand coercion removed), in LDP/STP modifier mapping (`.F/.X/.I` act as `.B`), in P-space round-1 cell 0 (= CORESIZE−1), and in the CLI (first-mover rotation + P-space threading across rounds). Two deliberate divergences are documented: `VERSION` reports 94 (pMARS reports its own 92), and our expression evaluator is standard left-associative where pMARS 0.9.2's `eval.c` mis-associates chained subtraction (`a-b-c` → `a-(b-c)`) — library sources parenthesize to be portable under both. **Addendum (pMARS 0.9.4, native macOS build):** the evaluator bug is fixed in 0.9.4 (`8-4-2` → 2, matching us), the '88 quirks persist (SLT unchecked, `SEQ` mnemonic rejected), and the previously-disagreeing dwarf-vs-impring golden config now agrees — those library outcomes agreed. See §11 for the expanded checks.

**Version 0.4 — 2026-08-08** (0.4: §4/§9 — Engine gains `startingSlot` for match first-mover rotation: the first cycle begins mid-pass at that warrior. §3.4 cell-0 convention implemented by the match coordinator as "survivors count if survived, else 0", round-1 initial all-zeros — V11 remains open pending pMARS comparison.)

**Version 0.3 — 2026-08-08** (0.1 approved 2026-08-07 · 0.2 §10: all warriors place randomly · 0.3 §10: placement `mode` — `random` default, `canonical` = pMARS W1-at-0; identical outcome distributions, presentation/parity only)
This document specifies the simulation engine and assembler for the macOS Core War app: the data model, execution semantics, event schema, and conformance plan. It deliberately excludes UI design (see [the UI specification](ui-spec.md)).

---

## 1. Scope & design principles

1. **One engine, '94 semantics.** The engine implements ICWS'94-draft semantics only. The '88-compatibility mode is an *assembler* dialect (restricted syntax + validity rules + default-modifier mapping); '88 warriors assemble into '94 load code and run on the same engine.
2. **Pure and deterministic.** The engine is a value-semantics state machine. Identical inputs (config, loaded warriors, placement addresses, starting slot and incoming P-space) → same execution, bit for bit. No RNG, no clocks, no I/O, no UI dependencies inside the engine. Randomness (placement) happens in the loader, from a recorded seed.
3. **Event-sourced.** Every state mutation is described by an emitted event carrying enough information to *invert* it. The event stream is the single source of truth for rendering, step-back/scrubbing, provenance ("who wrote this cell"), and post-mortems. Consumers never poke the engine's internals.
4. **The engine models one round.** Matches (N rounds, scoring, P-space persistence, seed schedule) are a thin coordinator *above* the engine.
5. **Conformance is tested, not assumed.** Every semantic corner listed in §13 gets a micro-test, plus golden battles compared against pMARS.

## 2. Definitions & notation

- **M** — core size (number of cells). All addresses and field values live in **Z_M = {0, …, M−1}**.
- **Field arithmetic** is mod M, results normalized into [0, M). "Negative" numbers are represented by their mod-M complement: −1 ≡ M−1.
- **Comparisons are unsigned** over [0, M). Consequence (classic gotcha): under `SLT`, the value −1 (= M−1) is *large*, not small.
- **All addressing is relative** to the executing instruction's address; there are no absolute addresses in Redcode source. "A-pointer" and "B-pointer" below are *offsets from the current PC*; the resolved absolute cell is `(PC + pointer) mod M`.
- A **cell** holds one whole instruction. The core is not byte-addressable.

## 3. Data model

### 3.1 Instruction

One core cell = one `Instruction`, a value type with five components:

| Component | Domain |
|---|---|
| `opcode` | `DAT MOV ADD SUB MUL DIV MOD JMP JMZ JMN DJN SPL SEQ SNE SLT NOP LDP STP` (`CMP` = alias of `SEQ`, normalized at assembly) |
| `modifier` | `.A .B .AB .BA .F .X .I` |
| `aMode`, `bMode` | `#` immediate, `$` direct, `*` A-indirect, `@` B-indirect, `{` A-indirect w/ predecrement, `<` B-indirect w/ predecrement, `}` A-indirect w/ postincrement, `>` B-indirect w/ postincrement |
| `aValue`, `bValue` | Z_M |

Notes:
- After assembly there is no "missing operand" or "no modifier": every instruction is fully explicit. One-operand source forms are completed by the assembler (§7).
- Representation guidance (non-normative): a plain Swift struct (~16 bytes) is fine; a 55,440-cell core is under 1 MB. Clarity over bit-packing.

### 3.2 Core

`core: [Instruction]`, length M. Initial fill: every cell `DAT.F $0, $0` (the standard background; a configurable fill is a possible later option, not v1).

The core carries **no ownership metadata**. Ownership/provenance is a *derived* view that consumers fold from the event stream (§8). This keeps engine semantics exactly ICWS and keeps snapshots small.

### 3.3 Warriors & processes

A **loaded warrior** entering the engine:

| Field | Meaning |
|---|---|
| `id` | stable small integer (also event tag) |
| `name`, `metadata` | from `;name`, `;author`, `;strategy` comments (display only) |
| `code: [Instruction]` | length ≤ `maxLength` |
| `orgOffset` | start offset within `code`, from `ORG`/`END` (default 0) |
| `loadAddress` | absolute cell where `code[0]` is copied (chosen by loader, §10) |

At round start each warrior gets a **process queue**: a FIFO of absolute addresses (program counters), initialized to `[ (loadAddress + orgOffset) mod M ]`.

- Queue capacity: `maxProcesses`. An enqueue against a full queue is **silently dropped** (this is how `SPL` saturates).
- A warrior is **alive** iff its queue is non-empty. It is eliminated the moment its queue empties.

### 3.4 P-space (optional per battle)

- Per-warrior private array `pspace: [Z_M]` of length `pspaceSize` (default `max(1, M/16)`; 500 at M=8000).
- Persists **across rounds within a match**; the engine receives each warrior's P-space at round start and returns it at round end; the match coordinator owns storage between rounds and clears it between matches.
- Indexing: always `index mod pspaceSize`.
- **Cell 0** begins at `CORESIZE−1` in round one. STP may write to it during a round. At each round boundary the coordinator stores the number of survivors for a living warrior and zero for an eliminated warrior.
- If P-space is **disallowed** for the battle, `LDP`/`STP` are rejected at assembly time (clear error), so the engine never sees them. (`PIN`/shared P-space: out of scope, §12.)

### 3.5 Battle configuration

| Parameter | Default | Notes |
|---|---|---|
| `coreSize` (M) | 8000 | user-variable; presets: standard 8000, tiny 800, nano 80 |
| `maxCycles` | 80,000 | tie declared when reached (§4) |
| `maxProcesses` | 8000 | per warrior |
| `maxLength` | 100 | per warrior |
| `minSeparation` | 100 | placement constraint (§10) |
| `pspace` | disabled | `{enabled, size}` |
| `dialect` | '94 | **per warrior**: `icws94` or `icws88` (assembler-level, §6) |

Preset bundles: **Standard** (8000/80k/8000/100/100), **Tiny** (800/8k/800/20/20), **Nano** (80/800/80/5/5). Read/write limits: out of scope v1 (§12); the read and write pointers in §5 are therefore always equal.

## 4. Scheduling & round lifecycle

- **Turn order** is the warrior load order, fixed for the round. (The match coordinator rotates who is "first" across rounds.)
- A **cycle** = one pass over all *living* warriors in turn order; each executes exactly **one instruction**, popped from the front of its queue. Process count never buys execution speed — many processes share the warrior's one-instruction-per-cycle budget; that's the fairness invariant of the game.
- The cycle boundary is fixed at the starting slot for the entire round. Reaching this slot completes a pass even if the starter has since died. For example, the second round of a duel visits W2 then W1 before counting cycle one. An elimination that decides the round takes effect immediately.
- **Elimination** is immediate: a warrior whose queue empties mid-cycle is skipped by all subsequent scheduling.
- **Round end**, whichever comes first:
  1. **Last-standing:** alive count drops to 1 (winner) — or 0 is impossible (executions are sequential; the last death leaves ≥1 alive… except solo mode, below).
  2. **Cycle limit:** cycle counter reaches `maxCycles` with >1 alive → tie among survivors.
- **Solo mode** (1 warrior loaded — a first-class sandbox case for learning): round runs until the warrior dies or the cycle limit is reached; "outcome" is survived/died, no winner semantics.
- **Stasis detection** in the UI compares core, queues, living warriors, P-space and next turn at cycle boundaries. An exact recurrence with multiple survivors can pause playback and explain a guaranteed tie. Solo survival never triggers a tie prompt. The engine retains its original cycle limit.

## 5. Execution semantics

### 5.1 Pipeline (per instruction, per the '94 draft's buffered semantics)

1. **Pop** PC from the front of the warrior's queue.
2. **Fetch:** `IR ← copy of core[PC]` (instruction register). Execution uses `IR` even if operand side effects overwrite `core[PC]` mid-instruction.
3. **Evaluate A-operand** (fully, side effects committed to the live core, *before* B):
   - `#`: A-pointer ← 0 (i.e., the A-instruction *is* the current cell).
   - `$`: A-pointer ← `IR.aValue`.
   - Indirect (`* @ { < } >`): let `mid = (PC + IR.aValue) mod M`. The *indirection field* is `core[mid].aValue` for `* { }` and `core[mid].bValue` for `@ < >`.
     - Predecrement (`{ <`): decrement the indirection field in `core[mid]` (mod M) **first**; the decremented value is then used.
     - A-pointer ← `IR.aValue + (indirection field)`.
     - Postincrement (`} >`): increment the indirection field in `core[mid]` **after** the snapshot in the next step.
   - **Snapshot:** `IRA ← copy of core[(PC + A-pointer) mod M]` (taken before postincrement is applied).
4. **Evaluate B-operand** identically → B-pointer, snapshot `IRB`. A's side effects are already visible to B's evaluation.
5. **Execute** `IR.opcode` with `IR.modifier`, reading from the snapshots `IRA`/`IRB`, writing to the **live core** at `dst = (PC + B-pointer) mod M`.
6. **Queue continuation** (append to the tail of this warrior's FIFO), per opcode table below. `DAT` and a division by zero queue nothing → the process dies.

Operands are **always** fully evaluated with side effects, for every opcode — including `DAT`, `NOP`, and `JMP`'s unused B-operand. (Idioms like decrement-gates depend on this.)

### 5.2 Modifiers: field selection

Let A = the A-snapshot `IRA`, B = the B-target. The modifier selects (source → destination) field pairs:

| Modifier | Pairs |
|---|---|
| `.A` | A.a → B.a |
| `.B` | A.b → B.b |
| `.AB` | A.a → B.b |
| `.BA` | A.b → B.a |
| `.F` | A.a → B.a **and** A.b → B.b |
| `.X` | A.a → B.b **and** A.b → B.a |
| `.I` | whole instruction (for `MOV`/`SEQ`/`SNE`; comparisons compare *all five components*). For arithmetic, `.I` behaves as `.F`; for `SLT`/`LDP`/`STP`, as `.F`/`.B`-family per table in §5.3 (V8) |

For **one-sided** opcodes (`JMZ`, `JMN`, `DJN` — which test/decrement the B-target only), the modifier's *destination side* selects the field(s): `.A`/`.BA` → a-field; `.B`/`.AB` → b-field; `.F`/`.X`/`.I` → both fields.

### 5.3 Opcode semantics

"skip" = queue `PC+2`; "next" = queue `PC+1`; "jump" = queue `(PC + A-pointer) mod M`. All arithmetic mod M.

| Opcode | Effect | Continuation |
|---|---|---|
| `DAT` | none (operands still evaluated) | **none — process dies** |
| `MOV` | copy selected field(s) (or whole instruction, `.I`) from A-snapshot into B-target | next |
| `ADD SUB MUL DIV MOD` | for each selected pair: `B.field ← B.field op A.field` (B is dividend: `DIV #2, x` halves x). `DIV`/`MOD` with a zero divisor: **process dies**; with `.F`/`.X`, the pair whose divisor is non-zero still writes (V4) | next (unless died) |
| `JMP` | — | jump (B-operand unused but evaluated) |
| `JMZ` | test B-target field(s) | jump if **all** tested = 0, else next |
| `JMN` | test B-target field(s) | jump if **not all** tested = 0, else next (V5) |
| `DJN` | Decrement the selected live destination fields. Separately decrement the corresponding buffered B fields modulo the core size. | Jump if any decremented buffered field is nonzero. A postincrement can make the two results differ. |
| `SEQ`/`CMP` | compare selected pairs (`.I`: entire instructions, all five components) | skip if **all** pairs equal, else next |
| `SNE` | same comparison | skip if **any** pair differs, else next |
| `SLT` | unsigned compare | skip if **all** selected pairs satisfy A.field < B.field, else next |
| `SPL` | — | queue **next first, then jump target**: append `PC+1`, then append `(PC + A-pointer)` (V3). Second append silently dropped if queue full (first always fits — we just popped) |
| `NOP` | none (operands evaluated) | next |
| `LDP` | `B.field(s) ← pspace[A-value mod pspaceSize]` — loads via the A-*value*, writes selected field(s) of B-target | next |
| `STP` | `pspace[B-value mod pspaceSize] ← A.field` — stores selected A-field via the B-value as index | next |
| `DJZ` | decrement B-target field(s) in core, then test (as `DJN`) | jump if **all** tested (post-decrement) = 0, else next ⚠︎UNVERIFIABLE — no pMARS referent (Dewdney 1984, §6) |
| `JMG` | test B-target field(s) (as `JMN`; the 1984 column's "greater than zero" read as non-zero — values are unsigned mod M) | jump if **not all** tested = 0, else next ⚠︎UNVERIFIABLE — no pMARS referent (Dewdney 1984, §6) |

### 5.4 Default modifiers ('88-compat mapping, also applied to modifier-less '94 source)

| Opcodes | Default |
|---|---|
| `DAT NOP` | `.F` |
| `MOV SEQ SNE CMP` | `.AB` if aMode `#`; else `.B` if bMode `#`; else `.I` |
| `ADD SUB MUL DIV MOD` | `.AB` if aMode `#`; else `.B` if bMode `#`; else `.F` |
| `SLT LDP STP` | `.AB` if aMode `#`; else `.B` |
| `JMP JMZ JMN DJN SPL DJZ JMG` | `.B` |

V6 RESOLVED (see v0.5 header): pMARS load listings put `NOP` with `DAT` (`.F`), not in the jump row — the table above reflects the confirmed behaviour. `DJZ`/`JMG` take the jump-family default by construction (no referent to check).

## 6. Dialects

**`icws94`** (default): full instruction set, all 8 modes, explicit or defaulted modifiers. Accepts the historical `DJZ`/`JMG` mnemonics as a **warned superset** (diagnostic: Dewdney-dialect opcode, not ICWS'94, not pMARS-portable) so that `;redcode-94` load files emitted from `dewdney84` warriors round-trip; feeding such a load file to pMARS fails at pMARS, by design.

**`icws88`** (per warrior; auto-applied by a `;redcode-88` header — an explicitly passed dialect, CLI `--dialect88` or API parameter, overrides the header):
- Opcodes limited to: `DAT MOV ADD SUB JMP JMZ JMN DJN CMP SLT SPL` (11).
- Modes limited to: `# $ @ <`.
- Use `END label` to set the entry point. Strict ’88 rejects `ORG`.
- Explicit modifiers are a **syntax error**; defaults (§5.4) applied.
- ICWS'88 operand-validity rules enforced at assembly (e.g., `DAT` operands must be `#` or `<`; jump-family A-operand must not be `#`; write-target B-operand must not be `#`). See V7 for the pMARS exceptions.
- Runtime semantics: none — '88 warriors run as assembled '94 load code, which the '94 draft was explicitly designed to make behavior-identical.

**`dewdney84`** (per warrior; auto-applied by a `;redcode-84` header — an app-private convention, since 1984 Redcode predates headers; CLI `--dialect84`). The "book dialect": the May 1984 Scientific American column plus `SPL` from March 1985 — what *The Armchair Universe* prints. Sources: corewar.co.uk/dewdney/1984-05.htm, /1985-03.htm; the March 1984 Guidelines (cwg.txt) differ (8 ops, no JMG, jump targets in B) and are NOT this dialect.
- Mnemonics: `DAT MOV ADD SUB JMP JMZ JMG DJZ CMP SPL` (10; mnemonic-based like '88 — `SNE`/`SEQ`/`DJN`/`JMN` as written tokens are rejected).
- **`CMP` assembles to the `SNE` opcode** — 1984 CMP skips on *unequal*; ICWS'88 flipped the polarity before '94 renamed the flipped op `SEQ`.
- `DJZ` = `DJN` with the test inverted (decrement B, jump A on zero); `JMG` = `JMN` (the column's "greater than zero" read as non-zero — stored values are unsigned mod M). Both engine opcodes are ⚠︎UNVERIFIABLE — no pMARS referent; semantics rest on the primary sources alone.
- Modes limited to: `#`, bare direct, `@`. No `<`, no modifiers (syntax errors); defaults per §5.4 unchanged.
- Operand validity (a **principled reconstruction** — 1984 aborted illegal references at *runtime*; we validate at assembly): writes and jump targets must be addressable (`MOV/ADD/SUB` B ≠ `#`; `DJZ` B ≠ `#`; A of `JMP/JMZ/JMG/DJZ/SPL` ≠ `#`); compares and tests may be immediate (`CMP x, #n` is a book idiom); `DAT` operands `#` or bare, never `@`.
- Runtime semantics: none beyond the two historical opcodes — '84 warriors run as assembled '94 load code. **Documented divergences from true 1984:** field-wise arithmetic, not whole-word (identical on `DAT` targets, i.e. nearly all book listings; differs when `ADD`/`SUB` hits a live instruction); `JMG` non-zero reading; assembly-time validation instead of runtime kills; `SPL` (and thus multi-process scheduling) included per the 1985 column. The fully-faithful whole-word 1984 machine was considered and **shelved** (cost/benefit, 2026-08-09).

## 7. Assembler

Pipeline: **lex → parse → substitute `EQU` → evaluate expressions → resolve labels → apply default modifiers → validate (dialect rules, length ≤ maxLength, P-space allowed?) → emit load code**.

- **Syntax:** one instruction per line; `; comment`; labels (leading identifier); operands comma-separated; missing B-operand completed per standard convention (V9 — e.g., `JMP 5` → B becomes `$0`; `DAT 5` → the given operand lands in the B-field with A `#0`).
- Opcodes, modes, modifiers and pseudo-ops ignore case. Labels and EQU names are case-sensitive and share a namespace. Pending labels on a definition become aliases. Counter references in EQU text resolve where the definition is used.
- The assembler accepts `ORG expr`, `END [expr]`, single-line `EQU` expressions or operands, and nested `FOR expr` … `ROF` blocks.
- FOR evaluates its count at the point of use. Earlier labels are relative, and earlier definitions, battle constants and enclosing counters are available. The last preceding label is the optional counter. It runs from 1 through the count and joins names with `&` using at least two digits. Nonpositive counts skip the entire block including assertions. An active END stops assembly. Header metadata belongs outside blocks.
- The assembler permits up to 16 nested levels and 1,024 iterations per block. All blocks share 8,192 body line visits and 512 KiB of visited UTF-8 line content, including skipped text and closing directives. The warrior length limit still applies. Diagnostics and emitted instructions retain original source line numbers.
- **Expressions** support checked integer arithmetic, labels as relative offsets, comparisons and logical operators such as unary `!`. Assertions can group terms in parentheses. Comparisons have equal precedence and associate left to right. Both sides of logical operators are evaluated. Overflow and division by zero produce line diagnostics. Expression EQU definitions expand as text before parsing. Only explicit parentheses group their terms. Expansion is limited to 64 levels and 16,384 cumulative input bytes per expression, with a 1 MiB substitution budget across the assembly. The parser limits nesting to 64 and unary or primary terms to 256. Evaluation limits depth to 64 and visits to 4,096 per expression.
- Entry expressions wrap modulo core size. The last ORG sets the entry point. END can supply it if ORG is absent or resolves to zero. The final entry must be within the program. A top-level END terminates the metadata scan as well as assembly. An assertion must start a comment-only line. Label references in the assertion are relative to the next instruction at that point.
- **Predefined symbols** include `CORESIZE, MAXPROCESSES, MAXCYCLES, MAXLENGTH, MINDISTANCE, PSPACESIZE, VERSION, WARRIORS, ROUNDS`. `CURLINE` counts the instructions emitted so far, starting at zero. A match assembles with its chosen round count. The single-battle editor uses one round.
- **`;assert expr`** — evaluated at load time against the battle config; failure blocks loading with a clear message. Essential for core-size-portable warriors (e.g., `;assert CORESIZE % 4 == 0`).
- **Metadata comments** parsed for display: `;redcode(-88|-94)?`, `;name`, `;author`, `;strategy` (multi-line accumulate).
- **Errors** carry line/column and message; multiple errors reported per pass where possible (the editor shows them inline).
- **Load-file text export/import** (fully explicit instructions, one per line) — for debugging, for feeding identical code to pMARS in golden tests, and as the stable interchange format.

## 8. Event schema

The engine's output is an ordered stream of **StepRecords**, one per executed instruction:

```
StepRecord {
  cycle: Int                  // scheduling pass number
  warrior: WarriorID
  pc: Address                 // absolute cell executed
  instruction: Instruction    // the IR (as fetched)
  events: [Event]             // in occurrence order
}
```

`Event` cases and payloads:

| Event | Payload | Notes |
|---|---|---|
| `operandResolved` | side (A/B), mode, raw value, indirection cell?, final absolute address, snapshot | powers the UI decode line ("`@-2` → B-field of 3998 → 4023") without the UI re-implementing semantics |
| `coreRead` | address | emitted for operand snapshots and comparisons; powers scanner-sweep visualization |
| `coreWrite` | address, **before**: Instruction, after: Instruction, cause (`moveDest / arith / decrement / increment`) | the invertibility workhorse |
| `taskQueued` | warrior, address, reason (`continuation / jump / skip / split`) | |
| `taskDropped` | warrior, address | enqueue hit `maxProcesses` cap |
| `processDied` | warrior, pc, cause (`executedDAT / divideByZero`) | = popped and not requeued |
| `warriorEliminated` | warrior, cycle | queue became empty |
| `pspaceRead` / `pspaceWrite` | warrior, index, (before, after for write) | |
| `roundEnded` | reason (`lastStanding / cycleLimit / stateRepeat`), survivors, cycle | terminal record |

**Invertibility invariant:** every mutating event carries its prior value; a `StepRecord` is the atomic undo unit. Step-back = apply a record's inverse events in reverse order and restore the popped PC to the queue head. This invariant is *tested* (property test: N random steps forward, N back, state hash identical).

**Standard consumers** (all outside the engine): renderer (folds writes/reads/exec into dirty cells + decay), recorder (ring buffer or full log → scrubber), provenance index (`lastWriter[address] = (warrior, cycle)` → click-to-inspect and the "what killed me" post-mortem: on `processDied(executedDAT)`, look up `lastWriter[pc]`), match coordinator (consumes `roundEnded`).

## 9. Engine API surface (conceptual)

```
Engine.init(config, warriors: [LoadedWarrior])   // placement already decided (§10)
engine.step() -> StepRecord?                      // nil once round ended
engine.run(maxSteps:) -> [StepRecord]             // batched, for full-speed UI & headless
engine.core / engine.queues / engine.cycle / engine.aliveWarriors   // read-only views
engine.outcome -> RoundOutcome?
engine.snapshot() / Engine(restoring:)            // value-type state capture (instant reset)
```

Poke-the-core (pause-time cell editing, manual placement) is *not* an engine mutation API: the UI edits a snapshot and constructs a fresh engine from it — keeps the engine's event history the complete truth for any run.

The CLI and UI both use [MatchRunner](../Sources/CoreWarKit/MatchRunner.swift). It draws seeds, places warriors, rotates the first mover and carries P-space, committing the new state only after a successful round. The UI runs a match on a separate actor and accepts results only from the current match.

## 10. Determinism, placement & replay

- Seeded placement has two **modes**, both drawing from a **SplitMix64** PRNG seeded by a recorded 64-bit seed, with every placed warrior satisfying `minSeparation` from all already-placed warriors:
  - **`random`** (app default): every warrior, the first included, places uniformly at random. Keeps the display from pinning W1 to the top-left corner every fight.
  - **`canonical`**: the pMARS convention — warrior 1 pinned at address 0, the rest random. For parity, reproduction of published fights, and golden tests.
  - Outcomes are rotation-invariant on the ring, so the two modes have **identical outcome distributions** — only relative offsets matter. The modes draw differently from the PRNG, so a given seed yields different (individually reproducible) layouts per mode. Manual placement overrides per warrior (sandbox feature).
- Each match result captures the rules, loaded code, actual placements, starting slot, incoming P-space and round seed. The UI retains the assembled source and source lines alongside the results. Rewatch seeks to zero on the existing timeline. Reset loads the editor buffers.
- The CLI option `--seed N` supplies the match master seed. `--round-seed N` uses the sandbox placement seed directly for a single round. Repeat a battle with identical code, config, order, placement mode and pins. Manual placements use `--place`.
- Engine is single-threaded by construction; it may *run on* a background thread, but there is no internal concurrency.

## 11. Conformance plan

1. **Micro-tests** — one per semantic corner, each a tiny warrior + expected core/queue state after k steps. Cover at minimum: each entry in §13; evaluation-order side effects (`MOV <1, 1`-style); postincrement visibility (A's `>` visible to B's evaluation; self-referential `>`/`}` cases); `SEQ.I` sensitivity to opcode/modifier/mode differences; unsigned `SLT` with M−1; `SPL` at process cap; imp baseline (`MOV 0, 1` walks forever); dwarf bombing cadence.
2. **pMARS outcome checks** — set `PMARS` to a local 0.9.4 executable and run `swift test --filter PMARSComparisonTests`. The [141 comparisons](../Tests/CoreWarUITests/PMARSComparisonTests.swift) cover all library pairs on two presets, both introductory lesson runs, rotated limits, DJN aliasing and P-space. They check win, loss and tie totals. Full trace equivalence and final memory checksums remain outside this comparison.
3. **Property tests** — step-back inversion (§8); mod-M normalization (no field ever outside [0, M)); determinism (same replay token twice → identical event streams).

## 12. Out of scope for v1 (explicitly)

Read/write limits (`readLimit`/`writeLimit`), `PIN`/shared P-space, evolver-generated warriors, custom core background fill, multi-warrior scoring formulas (coordinator reports raw win/tie/loss tallies; formulas are presentation).

The current [pMARS 0.9.4 suite](../Tests/CoreWarUITests/PMARSComparisonTests.swift) checks 144 battle outcomes, 26 assembled listings and eight acceptance or rejection cases, including strict ’88 mode. The older register below records the original engine checks.

## 13. Verification register — RESOLVED (v0.5, empirically vs pMARS 0.9.2)

| # | Question | Verdict |
|---|---|---|
| V1 | `-c` cycle counting | **Per-warrior scheduling passes** (outcome flip at exactly T+1 with a timer warrior). We matched. |
| V2 | First mover | The match runner rotates the first mover by one slot each round. The cycle limit always counts full passes from that slot. |
| V3 | `SPL` queue order | **PC+1 first, then split target.** We matched (outcome probe + trace). |
| V4 | `DIV/MOD` one zero divisor | **Non-zero pair still writes; process then dies.** We matched (all 6 variants + both-zero control). |
| V5 | `JMN.F` and `DJN.F` | Jump if any selected field is nonzero after any decrement. DJN tests the buffered operand. The 0.9.4 suite includes postincrement aliasing for all seven modifiers. |
| V6 | Default modifiers | Table confirmed **except NOP → `.F`** (groups with DAT, not the jump family). Fixed. |
| V7 | ICWS'88 validity | Core table confirmed. pMARS quirks adopted: **no SLT check at all; mnemonic-based rejection** (SEQ illegal, CMP legal); DAT direct operands rejected (our '88 `#`-coercion removed). |
| V8 | `.I` for SLT/arith; LDP/STP modifiers | `.I` preserved through assembly, executes as `.F` for arithmetic/SLT (matched). **LDP/STP: `.F/.X/.I` act as `.B`** — fixed. |
| V9 | Completion; case sensitivity | **Single-operand only DAT/JMP/SPL/NOP** (DAT→B with `#0` A; others→A with `$0` B); bare forms illegal. **Symbols case-sensitive** (opcodes/modes/pseudo-ops case-insensitive). Both fixed. |
| V10 | Predefined symbols | **Exactly 9**: CORESIZE MAXPROCESSES MAXCYCLES MAXLENGTH MINDISTANCE PSPACESIZE VERSION WARRIORS ROUNDS, tracking config. Matched. `VERSION`: we report 94; pMARS reports its own 92 (deliberate, documented). |
| V11 | P-space cell 0 | Round-1 initial = **CORESIZE−1** ("no previous result") — fixed. Between rounds: **survivors-count-or-0** — confirmed. STP-writable within a round, clobbered by the boundary write — confirmed. |

**Golden batteries:** 6 classic pairs × 3 placements × 2 core sizes: 30/36 outcome-identical; all 6 disagreements traced to pMARS 0.9.2's expression-evaluator bug (chained subtraction right-associates), not to runtime semantics — our evaluator follows the standard, and library sources parenthesize chained subtraction for portability under both. Also confirmed: warrior 1 loads at address 0 under `-F`. Not adopted: pMARS's rejection of `minDistance < maxLength` configs (deliberate-overlap experiments are a sandbox feature; noted §3.5).

**Historical opcodes — outside the register's scope (v0.6).** The register above is closed and stays closed: it covers the ICWS'94 instruction set, whose semantics all have a pMARS referent. The Dewdney historicals `DJZ`/`JMG` (§5.3, §6) have **no referent** — pMARS never implemented them — so their semantics rest on the primary sources alone (the May 1984 column) and carry `⚠︎UNVERIFIABLE` annotations in code where the '94 opcodes carry `V*-CONFIRMED`. They are a separate category ("historical, no referent"), not reopened register items.

---

*Next companion docs: `ui-spec.md` (core view, decode line, scrubber, inspector), `library.md` (curriculum warriors + template knobs).*
