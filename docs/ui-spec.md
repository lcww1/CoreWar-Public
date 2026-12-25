# Core War UI Specification

**Version 0.3 — 2026-08-08** (0.1 approved 2026-08-07 · 0.2 amends §4.1: transport slimmed for 13″ · **0.3 restructures for the M4 content scale** — two changes, designed via a four-lens review after the sidebar and editor outgrew their M2 shapes:
1. **Unified selection spine.** One app-wide *selected warrior* drives the sidebar roster highlight, the editor buffer, and the inspector's warrior focus (⌘1–⌘8 select directly; the ⌘1–3 pane-focus reservation in §13 is repurposed). The editor's per-warrior segmented tabs — which broke at 3+ warriors — are replaced by a color-chip pop-up. Pin-address fields move from roster rows to the Warrior inspector.
2. **The Library window.** Scenarios, the curriculum, templates, and the new field-guide pages move out of the sidebar into a single-instance auxiliary window (⌘⇧L, master–detail, default position trailing) — reference content is summoned, not resident, and finally gets the width its annotations were written for. Hardening rules: every Load action re-keys the main window (bare-key transport must never silently die) and selects the receiving slot. The sidebar returns to Battle + Roster, reclaiming space for M5's match panel. Known platform caveat: from a fullscreen main window the Library opens in a separate Space.)

**Version 0.2 — 2026-08-08** (0.1 approved 2026-08-07; 0.2 amends §4.1 for 13″ displays: transport bar slimmed — icon-only Reset/New-Seed, compact fixed-slot cycle readout "c N", constant-width phase badge, and the seed field relocated to the sidebar's Battle section. Rationale: the bar must *naturally* fit the centre column at typical window sizes; relying on SwiftUI text compression caused run-time reflow, and rigid slots without slimming caused overflow.)
**Status:** for review. Companion to [`engine-spec.md`](engine-spec.md) v0.1 (approved). Items marked ⚠︎OPEN are collected in §16.

This document specifies the macOS app around the engine: layout, the core view, time controls, the learning affordances, editor, library, and rendering architecture. Everything here is a *consumer* of the engine's event stream; nothing here adds semantics.

---

## 1. Purpose & guiding principles

1. **Optimize the inner loop:** edit → assemble → watch → understand → edit again. Every arrow gets a keystroke; a full lap (tweak source, reset, watching again) must cost < 2 seconds and zero dialogs.
2. **Sandbox first.** The default mode is one instrumented round with full history. Matches are a later, separate mode.
3. **Always answer "what just happened?"** Stepping shows resolution chains; history is scrubbable; every death has a discoverable cause. If the user is ever confused, that's a missing feature, not their fault.
4. **The core is the hero.** The battle view gets the space, the drama, and the polish; chrome stays quiet.
5. **Instrumentation is free.** Recording is always on, at every speed. There is no "debug mode" — the tool *is* the debug mode.

## 2. App structure

Single window, three columns, resizable and collapsible:

```
┌────────────┬──────────────────────────────────┬──────────────────┐
│ SIDEBAR    │ TRANSPORT BAR                    │ EDITOR           │
│            ├──────────────────────────────────┤ (tab per         │
│ battle     │                                  │  warrior)        │
│ config     │            CORE VIEW             │                  │
│ roster     │                                  │ source ·         │
│ library    │                                  │ inline errors ·  │
│ templates  ├──────────────────────────────────┤ assembled view   │
│            │ DECODE LINE                      ├──────────────────┤
│            │ TIMELINE SCRUBBER                │ INSPECTOR /      │
│            │                                  │ POST-MORTEM      │
└────────────┴──────────────────────────────────┴──────────────────┘
```

- **Battle focus mode** (⌘⇧F): both side columns collapse; core view, transport, decode line, scrubber remain.
- The app owns one workspace across battle windows and restores the buffers, configuration and roster at cycle zero. The Xcode app stores its workspace, backups and My Warriors library in container Application Support. The standalone Swift package launcher continues to use the original Application Support workspace and Documents library.
- **File → Import Earlier Setup** previews the user-selected JSON and warrior folder independently and backs up the current workspace before switching. **Import Redcode** copies source files into My Warriors. **Export Warrior** writes the editor buffer to a user-selected destination. See [the file guide](help.md#bring-in-an-earlier-setup).

**Session states:** `Setup → Loaded(cycle 0) ⇄ Running ⇄ Paused → Ended`, plus time-travel (§4.3) orthogonal to Paused. Editor and config are always editable; changes apply at the next Load/Reset (a "pending changes" badge shows when live state is stale relative to buffers/config).

## 3. The core view

### 3.1 Geometry

- **Wrapping grid**, row-major, near-square (width = smallest W ≥ √M with W a multiple of 10; address 0 top-left). The ring topology is taught by the decode line and wraparound highlights, not by the layout. (A literal ring view for M ≤ ~2000 is a later novelty — §15. Shipped, and the radial-stripe annulus mode lifted the size bound: all cores, beads where arcs are legible, stripes below ~8pt.)
- **Zoom:** fit (default) → 16 px/cell → 48 px/cell, pinch/scroll-zoom with pan. Semantic zoom levels:
  - **L0** (< 6 px/cell): color only.
  - **L1** (6–47 px/cell): color + opcode-class glyph (⚠︎OPEN U4: glyph set — e.g., ✕ DAT, ▪ MOV, arrows for jumps, ⑂ SPL).
  - **L2** (≥ 48 px/cell): mnemonic text in cell (`MOV.I $0,$1`), owner-tinted.

### 3.2 Visual encoding

The core view is **always dark**, in both system appearances — a scope/terminal aesthetic; window chrome follows the system (⚠︎OPEN U3). Untouched background cells: `#1C1C1E` with a hairline grid visible only at L1+.

Warrior palette (Apple dark-appearance system hues; slots assigned in load order; the classic duel gets the colorblind-safe blue/orange pair):

| Slot | Color | | Slot | Color |
|---|---|---|---|---|
| W1 | orange `#FF9F0A` | | W5 | yellow `#FFD60A` |
| W2 | blue `#0A84FF` | | W6 | red `#FF375F` |
| W3 | green `#30D158` | | W7 | teal `#64D2FF` |
| W4 | purple `#BF5AF2` | | W8 | tan `#AC8E68` |

⚠︎OPEN U8: validate under deuteranopia/protanopia simulation; >8 warriors: generated hue rotation (out of expected use).

Event → visual mapping (folded from the engine stream):

| Event | Visual |
|---|---|
| `coreWrite` | cell fills writer's color at 100% brightness, decays over ~1 s to a persistent 60% "owned" tint |
| `coreRead` | brief outline pulse, owner color at 40%, fast decay — makes scanner sweeps visible |
| executed (StepRecord) | white-cored dot at PC with a short decaying trail in owner color |
| `taskQueued(split)` | one-frame fork pulse at the new PC |
| `processDied` | red ✕ flash at the cell (~500 ms) |
| `warriorEliminated` | roster status change + banner; core colors left as-is (the corpse is informative) |
| `pspaceRead/Write` | no core visual; inspector-only (§6) |

**Process markers:** every queued PC renders as a dot in owner color (next-to-execute brightest). Above a density threshold (> M/10 total processes, tuned later — ⚠︎OPEN U6) markers switch to a per-cell tint overlay so SPL-bombed cores read as a wash, not confetti.

**High-speed aggregation:** at speeds above ~1k ips, per-event flashes coalesce per frame; a cell's brightness that frame ∝ log(events touching it). Individual flashes are a paused/slow-speed luxury; heat is the fast-speed truth.

### 3.3 Interactions

| Gesture | Effect |
|---|---|
| hover | tooltip: address, disassembly, owner + "written cycle N" (from provenance index) |
| click | pin cell in Inspector (§6) |
| double-click (Paused/Loaded) | **poke-the-core**: edit the instruction in place (§6.1) |
| right-click | menu: Watch writes here · Watch region… · Copy disassembly · Jump to last writer (scrub) |
| drag warrior chip from roster (Setup) | **manual placement** at drop address; footprint span highlighted; `minSeparation` violations show a warning badge but are *allowed* in sandbox (deliberate overlap is a legitimate experiment); match mode enforces |
| while stepping | executed source/destination cells glow with a connecting arc (the decode line's chain, §5, drawn spatially — including wraparound arcs across the edge) |

## 4. Transport & time

### 4.1 Transport bar

`[Reset ⌘R] [New seed ⌘⇧R] · [⏮ step-back] [⏯ space] [step ⏭ .] [step-cycle ⇧.] [⏩ to-end] · speed slider · cycle counter · seed field · state badge`

- **Reset** reassembles the editor buffers with the current configuration, pins, placement mode and seed. **Rewatch** seeks to the start of the existing timeline. **New seed** rerolls placement.
- **Step** = one instruction (one StepRecord). **Step-cycle** = finish the current scheduling pass (one instruction per living warrior).
- **To-end** fast-forwards headless (rendering suspended except a progress pulse; recording continues — the whole run is scrubbable afterwards).
- **Seed field** holds the raw placement seed for a single battle or the master seed for a match. Each replay uses the recorded placement, starting slot, rules, code and incoming P-space.

### 4.2 Speed slider

Log-scale detents, instructions/sec: `1 · 4 · 15 · 60 · 240 · 1k · 4k · 15k · 60k · Max`. Max = unthrottled engine, 60 fps aggregated rendering. Below ~60 ips, per-instruction visuals animate; above, aggregation (§3.2) takes over; the decode line switches modes (§5).

### 4.3 Timeline scrubber & history model

- Horizontal strip under the decode line: 0 → current furthest cycle. Markers: eliminations (owner-color ticks), round end, pokes (branch glyph), watchpoint hits.
- **Drag to seek** any recorded step. The recorder takes a snapshot every 10,000 steps and at each poke. Playback pauses at 1,500,000 records. Rewind and replay remain available.
- **Determinism makes scrub-back non-destructive:** running forward from a scrubbed position replays the identical future, so history is never discarded by navigation alone. History *truncates only at a modification* — a poke (§6.1) branches: pre-poke history stays scrubbable up to the branch point; the forward segment is discarded (⚠︎OPEN U5). Step-back never crosses a poke boundary.
- While time-traveling, a "VIEWING CYCLE N / latest M" badge shows; all inspectors reflect the viewed moment.

### 4.4 Pause conditions (v1 set, checkboxes in transport overflow)

- Pause on warrior elimination (default **on**).
- Pause on write into a watched cell/region (set via right-click; watched cells show a subtle bracket).
- Pause at cycle N.

## 5. Decode line

One line, monospaced, directly under the core view. Modes:

- **Paused/stepping — "Last + Next":**
  `W2 dwarf · c1,204 · 4046: MOV.I $2, @2 — A:$2→4048 · B:@2→(B-field of 4048 = 7)→4055 · copied 4048→4055 ▸ next 4047`
  Arithmetic shows value deltas: `ADD.AB #4, $-1 — B-field of 4045: 3→7`. Deaths: `DAT.F $0,$0 — process died (last writer: W1 imp, c980 — click to jump)`. A second, dimmer line previews the next instruction to execute (queue head of the next warrior in rotation).
- **Slow run:** same, updating live.
- **Fast run:** aggregate ticker — `c14,200 · W1 2,041 procs · W2 12 procs · 3.1k writes/s` (per-warrior process counts + activity rate).

Every address mentioned in the decode line is hoverable (highlights the cell) and clickable (pins it in the Inspector). The decode line is rendered entirely from `operandResolved`/`coreWrite` event payloads — no semantics re-implemented.

## 6. Inspector & post-mortem

Right-column lower panel, three tabs (auto-switching to the relevant one):

- **Cell** (pinned by click): address, full disassembly, raw five components, owner chip + "last written by W1 at c980" with **Jump** button (scrubs there), watch toggle, **Edit** button (= poke, below).
- **Warrior:** name/author/strategy metadata, dialect badge, status, live process count + **process-count sparkline over the whole round** (the chart that narrates replicator-vs-bomber fights), cells-owned share, P-space table when enabled (index/value grid, writes flash).
- **Post-mortem** (auto-opens on elimination): cause chain — fatal instruction and cell, the process's final PC trail (last ~20 executed addresses), the killing write (who/when), with two jump buttons: **"Jump to the kill"** (the fatal execution) and **"Jump to when the bomb was planted"** (the killing write). This closes the learning loop on every lost fight.

### 6.1 Poke-the-core

Double-click a cell while Paused/Loaded → in-place editor (single-line Redcode field with the same assembler, '94 dialect, live error). Committing: UI takes the current snapshot, applies the edit, constructs a fresh engine from it (cycle counter continues; engine-spec §9), truncates forward history, drops a branch marker on the scrubber. Also available: "insert warrior at address…" for stacking experiments.

## 7. Editor

- **NSTextView-backed** (SwiftUI `TextEditor` can't do highlighting; ⚠︎OPEN U2: bare NSTextView vs STTextView package). SF Mono, 13 pt default.
- One **tab per rostered warrior**, tab tinted with the warrior's color. New/duplicate/rename; files live in the warriors folder.
- **Syntax highlighting** scopes: opcode, modifier, mode sigils, values, labels (definition vs reference), pseudo-ops, `EQU` names, comments, metadata comments (`;name` etc. distinct).
- **Inline errors:** squiggles + gutter markers from assembler diagnostics (line/col), error list strip at the bottom; ⌘E jumps to next error. Assemble-on-idle (~300 ms debounce) for live feedback; authoritative assemble at Load/Reset.
- **Dialect toggle** per tab ('94/'88) with auto-suggest ("no modifiers or '94-only tokens detected — treat as '88?"). '88 violations are errors with the standard's rule cited.
- **Assembled view** (⌘⌥A, split below source): the canonical load-file text — fully explicit modifiers/modes, resolved labels and expressions, org marker — line-linked to source (click either side highlights the other). This is how default modifiers stop being magic; it's also literally the engine input, buildable into golden tests.
- **P-space guard:** `LDP/STP` flagged as errors when the battle config has P-space disallowed (message says which setting to flip).

## 8. Roster & battle setup (sidebar, top)

- **Config:** preset segmented control (Standard · Tiny · Nano · Custom) expanding to fields: core size, max cycles, max processes, max length, min separation, P-space (off / on + size). Changes badge as pending until next Reset.
- **Roster:** ordered list (turn order), each row: color chip, name, dialect badge, source (buffer / library / template), placement (`auto` or pinned address — cleared by "New seed"), assembled length, remove/duplicate. 1–8 warriors; **1 is valid** (solo mode: outcome = survived/died — the natural first-lesson mode).
- **Load/Reset** button reflects state (`Load` in Setup, `Reset` after); shows the assembling → placing → ready progression on click (fast enough to read as one beat).

## 9. Library & templates (sidebar, bottom)

- **Library browser:** curriculum order, not alphabetical — Imp → Dwarf → Gemini → Mice → scanner → vampire → imp ring. Each entry: annotated source (comments are the tutorial), a one-line *what to watch* note, and a *suggested opponent*; actions: **Add to roster** (read-only reference) or **Open as copy** (editable buffer). Bundled read-only; user edits always fork a copy.
- **Scenarios:** curated pairings with config + seed pinned ("Dwarf vs Imp — can the bombs catch it?"). One click = full setup, Loaded at cycle 0, paused.
- **Templates:** archetype cards (Bomber · Scanner · Replicator · Imp-ring) with knob controls (bomber: step, bomb `DAT` vs `SPL`; scanner: stride, run length; replicator: copy distance, brood count; ring: spiral count for coresize divisibility). Knobs show *why* hints ("step 4 tiles a mod-4 core; try 5 and watch it miss"). **Generate** → commented source into a new editor buffer (never opaque): the knobs teach, the output is honest Redcode to read and break.

## 10. Telemetry

- **Process-count sparkline** per warrior (Inspector Warrior tab; miniature version as a strip atop the scrubber, one line per warrior in its color).
- **Ownership share** (% of cells last-written per warrior) as a thin stacked bar above the scrubber. Both derived from the standard consumers; no engine additions.

## 11. Round end & match mode

- **Round end:** banner over the core view — outcome (`W1 imp wins · c14,202 · last-standing` / `Tie · cycle limit`), with actions: Rewatch (scrub to 0) · Reset · New seed · Edit. Core view remains scrubbable behind it.
- **Match mode (M5):** roster gains "Match: N rounds"; running shows a per-round results strip (tally chips, first-mover rotation, per-round seeds — each past round reopenable read-only in the scrubber), P-space persists per engine spec §3.4 with the Inspector's P-space table highlighting cell 0's result value between rounds. Raw tallies only (wins/ties/losses); no scoring formulas in v1.

## 12. Rendering & performance architecture

- **Engine actor** (background): owns Engine + recorder; emits per-frame batches of StepRecords to the main actor. UI never blocks on simulation; simulation never waits for rendering (bounded channel, batches coalesce).
- **Core view surface:** offscreen bitmap (one pixel block per cell) updated from dirty cells, drawn scaled with nearest-neighbor into SwiftUI `Canvas`; overlays (process dots, arcs, flashes) as vector layers on top. If profiling on a 55,440-cell core at Max speed shows Canvas failing 60 fps, promote to a Metal layer — same dirty-cell contract (⚠︎OPEN U1; decide end of M2).
- **Budgets:** 60 fps render at M ≤ 55,440; ≥ 1 M instr/sec headless at M = 8000; full-history recording for a standard 2-warrior round ≤ ~50 MB (StepRecords + 80 snapshots); ring-buffer cap at 1 M records with oldest-snapshot fallback for longer melees (config-exposed).
- Reset reuses buffers/textures; the < 2 s inner-loop lap (§1.1) is measured, not hoped for.

## 13. Keyboard shortcuts

See [Controls and keys](help.md#controls--keys) for board, editor and menu shortcuts. The focused timeline moves by one recorded instruction with each left or right arrow press.

## 14. First-run experience

The first battle opens paused at cycle zero. A hint offers playback keys and a five-minute lesson until the first instruction executes. Both entry points pulse on load and retain numbered labels while the battle is at the start.

**Guided experiment.** A separate window uses its own BattleSession, with no workspace bootstrap or saves. Dwarf goes first on Standard, Random, seed 42. Predictions reveal the first Imp copy and the next bomb. The learner scrubs three consecutive turns around the overwrite at 6908, changes a 4 to a 5 and records a second battle. The final page compares both processes at 3413 in cycle 7122 and jumps to the cycle limit. The lesson stops if the recorded evidence differs from the expected events. See [Help](help.md#try-the-five-minute-lesson) for the controls.

**Accessibility.** The core is one labelled focus target. ⌘G pauses and opens an address field plus five selectable nearby cells. Paused narration wraps. Round buttons show the winner number or an equals sign. The board honours Reduce Motion, Increase Contrast and Differentiate Without Color. Its animation clock stops after paused effects settle.

## 15. Milestone mapping

| Milestone | UI scope |
|---|---|
| **M2 — sandbox minimum** | window shell, core view (L0 + flashes + process dots), transport + speed + seed, decode line (paused + fast modes), minimal roster (2 buffers), config presets, round-end banner, first-run scenario |
| **M3 — learning layer** | scrubber + step-back + snapshots, inspector (cell/warrior) + provenance, post-mortem + jumps, poke-the-core, manual placement, watchpoints/pause conditions, inline editor errors + assembled view, source/dest arcs |
| **M4 — content & polish** | library browser + curriculum + scenarios, templates + knobs, telemetry strips, semantic zoom L1/L2, solo-mode framing, shortcuts complete |
| **M5 — match mode** | rounds/tallies UI, P-space toggle + inspector table, per-round scrub reopening; ring view if it still sparks joy |

## 16. Open questions register (⚠︎OPEN)

| # | Question | Settled by |
|---|---|---|
| U1 | Canvas+bitmap vs Metal for the core surface | profile at end of M2 against §12 budgets |
| U2 | NSTextView directly vs STTextView for the editor | spike during M3 |
| U3 | Core view always-dark (chrome follows system) | confirm in first M2 build |
| U4 | Opcode-class glyph set for semantic zoom L1 | design pass in M4 |
| U5 | Poke discards forward history vs keeps a read-only branch | start with discard; revisit if it stings |
| U6 | Process-marker → density-overlay threshold | tune live in M2 |
| U7 | Decode-line phrasing templates per opcode family | write during M2 with real fights on screen |
| U8 | Palette under color-vision-deficiency simulation | check in M2; blue/orange duel pair is the safe anchor |

---

*Companion docs: [`engine-spec.md`](engine-spec.md) (approved v0.1). Next: `library.md` (curriculum warriors + template definitions), authored during M4.*
