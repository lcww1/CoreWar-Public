# Core War — Help

*Draft v1 — the app's user manual. The in-app Field Guide (Library window → Field guide) carries condensed versions of these pages.*

---

## What is Core War?

Core War is a programming game from A. K. Dewdney's 1984 *Scientific American* columns. Warriors — tiny programs written in an assembly language called **Redcode** — are loaded into a shared ring of memory (the **core**) and take turns executing. They fight by overwriting each other: a process dies when it executes a `DAT` instruction (or divides by zero), and a warrior dies when its last process dies. Last warrior standing wins; survivors at the cycle limit tie.

This app is a laboratory for learning Core War by doing: write warriors, watch battles cell by cell, rewind time, and interrogate every death.

## Try the five-minute lesson

Choose **Help → Dwarf vs Imp — Five-Minute Lesson** or press **⌘⇧I**. You can also start from the sidebar or the first-run hint. The lesson uses a separate practice window. Restart or close it at any time. Your warriors, settings and recording stay in free play.

1. Predict where Imp will write. In the **Your turn** box, click a cell number or press the key shown beside it (**1**, **2** or **3**). Retry as often as you like. Press **Return** to continue after a correct prediction.
2. Follow Dwarf’s pointer at 3416. Predict the second bomb, then choose **Show me the deciding move**.
3. Inspect cell 6908. Replay **Imp’s write**, **Plant** and **Kill** with **1–3**, or use **⌘,** to step back one turn. Choose any nearby cell to see its addressing modes and who last wrote it. Press Escape to dismiss the explanation. Which instruction was there when Imp arrived?
4. Replace the **4** with **5** in Dwarf’s ADD instruction. Use **⌘R** or **Return** to reload and run. Only the stride changes. The Standard core, Random placement, seed 42 and turn order stay fixed.
5. Use **1–4** to compare the takeover, each warrior’s next turn and the final score. Open **Why does one digit matter?** for the arithmetic behind the result.

## Computing course

### 1. Why does Dwarf miss?

Choose **Help → Why does Dwarf miss?**, open the experiment from the Field Guide, or follow the link at the end of **Dwarf vs Imp**. Allow ten minutes. A [browser version and printable materials](https://lcww1.github.io/core-war-support/dwarf.html) are available separately.

1. **Mark a ring.** Use **Next mark** to add the stride to the current cell. Read the numbered path below the diagram. **Complete loop** goes to the first repeat. Compare the number of different cells for strides of 3, 4 and 5. The ring models a single pointer.
2. **Follow a moving target.** In an 8,000-cell core Dwarf acts first. Use **Closest pass**, then **Previous**. Compare the cell Dwarf writes with the cell Imp will run on that turn. Drop 0 is the first write. Does the gap ever become zero?
3. **Test your rule.** Choose a stride and an Imp start, then predict **Hit** or **Miss**. An independent Standard battle checks your prediction. Change just one setting. The previous trial stays visible for comparison until you leave this step.

Click an answer or press its numbered key. Press **Return** to continue after a correct answer. You can retry, go back or restart. Practice leaves the free-play battle and saved work alone.

### 2. Can an Imp be everywhere at once?

Choose **Help → Can an Imp be everywhere at once?**, use the Field Guide, or select **Next experiment** on the final page of **Why does Dwarf miss?** Allow ten minutes. The [browser experiment and printable materials](https://lcww1.github.io/core-war-support/imp.html) also work without the Mac app.

1. **Follow the queue.** Letters show where the processes will run. The front entry gets the next Imp turn. The heavy outline marks the cell Imp just wrote. Choose **Start**, **Previous**, **Next** or **Last** to inspect the trace.
2. **Compare three launches.** Every run spends its first turn on a jump or a split. Compare the furthest MOV cell after six turns. Watch what happens when two processes are waiting at one address.
3. **Save Clock.** Choose a launch and the number of ticks. Predict whether Clock will copy or stop. The replay opens at the decisive turn. Step back once, then change only the deadline or the launch and try again.

The practice match uses 80 cells and a 20-cycle limit. Each numbered turn starts with one Imp instruction followed by one Clock instruction. Turn 1 corresponds to engine cycle 0. Imp starts at 0 and Clock at 8. Clock counts down with DJN, then moves to 9 to run DAT. Saving Clock is the classroom challenge. Under the game rules both surviving warriors tie.

### 3. How does Seeker find Mice?

Choose **Help → How does Seeker find Mice?**, open it in the Field Guide or use **Next experiment** at the end of experiment 2. Allow ten minutes. The [browser lesson and handouts](https://lcww1.github.io/core-war-support/seeker.html) work independently.

1. **Predict the next check.** Seeker adds its stride to a pointer, then reads the B-field at that address. Choose with a click or a numbered key. Press **Return** after a correct answer. The underlined addresses show where Mice loaded. A dot marks a skip and an exclamation mark marks a flag.
2. **Compare cell 40.** Follow the same search twice, moving Mice from 31 to 32. The recorded value is what Seeker read at the time. Compare the turns on which Seeker checks, writes and Mice runs the cell.
3. **Beat the first split.** Choose a stride and a load address, then predict **Stop** or **Split**. The replay opens near Mice. Use **Start**, **Previous**, **Next** and **Last** to inspect every check. Change one setting to compare with your previous trial.

This isolated Tiny battle has 800 cells. Each turn Seeker executes first, then Mice. Turn 1 is cycle 0. Seeker loads at 0. Mice occupies 14 cells and begins running three cells after its load address. A split on turn 73 means both survive the classroom limit and tie. Free play can run longer.

### 4. Why does Gemini drift?

Choose **Help → Why does Gemini drift?**, use the Field Guide or continue from the last step of experiment 3. Allow ten minutes. The [browser activity, worksheet and teacher notes](https://lcww1.github.io/core-war-support/gemini.html) can be used without the Mac.

1. **Trace the pointer.** Each row shows the first three cells of a nine-cell program. Add the destination pointer’s address to its B-field to find where the next write lands. Predict with a click or a numbered key. Press **Return** after a correct answer.
2. **Test the second jump.** Use **Start**, **Previous**, **Next** and **Last** to compare key turns. Check what gets copied on turn 6 and what changes on turn 45. A heavy outline marks the jump target. Compare what runs at 202 on turn 93 before and after the repair.
3. **Predict the landing.** Follow uses the pointer to find the new MOV. Fixed jumps 100 cells from the current entry. Reset restores the copied pointer to 99 before making the same fixed jump. Try all three at hop 2 and again at hop 8. Choose **Stop** if Gemini runs DAT before it can continue.

Each trial uses an isolated 800-cell Tiny core. Gemini loads at 0 and begins at 2. A second program at 760 jumps in place. Each hop takes 46 turns. The trial ends on the first instruction after the selected jump, or earlier if Gemini stops. Turn 1 is engine cycle 0. Two survivors at the limit means a tie.

### 5. How does Fang trap an Imp?

Choose **Help → How does Fang trap an Imp?**, open the Field Guide or continue from experiment 4. Allow ten minutes. The [browser activity, worksheet and teacher notes](https://lcww1.github.io/core-war-support/fang.html) also work without the app.

1. **Aim a jump.** Read Fang’s move first, then Imp’s. The five cells show memory after both moves. The heavy outline follows the pointer and then stays on the second target. Click a prediction or press **1**, **2** or **3**. Use **Return** to continue after a correct answer.
2. **Find the next instruction.** Imp’s queue lists the next address first. Compare turns 8, 9 and 10 with **Previous** and **Next**. On step 4, go forward to turn 11 to see both warriors run the same instruction.
3. **Change the timing.** At stride 11 compare starts 20, 21 and 22. Choose **Erase** if Imp overwrites the second jump, **Trap** if it runs the jump, or **Past** if it has already moved beyond it. Predict to unlock all 14 turns. Try to trap Imp at strides 12 and 13.

The experiment uses an isolated 800-cell Tiny core. Fang loads at 0 and starts at 2. Imp starts at 20 to 26. Fang acts first on every turn. Turn 1 is engine cycle 0. Both warriors survive to the 14-turn limit even when Imp runs Fang’s code.

### 6. How do three Imps form a ring?

Choose **Help → How do three Imps form a ring?**, use the Field Guide or continue from experiment 5. Allow ten minutes. The [browser experiment, worksheet and teacher notes](https://lcww1.github.io/core-war-support/ring.html) also work without the app.

1. **Follow the queue.** Read clockwise from cell 0 at the top. Thick marks show MOV instructions, an arrow shows a copy and the numbers locate the waiting processes. The outlined card is next to run. Click an answer or press **1**, **2** or **3**, then **Return** to continue after a correct prediction.
2. **Watch the timing.** Use **Start**, **Previous**, **Next** and **Last** to replay the unlocked turns. Compare the contents of cell 4 on turns 4 and 5. Watch what happens to the first process on turn 8 when you enlarge the core.
3. **Try a different ring.** Short, Exact and Long describe where the turn 7 copy lands relative to the cell the first process needs. Change the spacing or use the minus and plus buttons to change the core size. The **[** and **]** keys decrease and increase the size. Press **1**, **2** or **3** to predict, then choose **Last** to count the survivors.

The isolated core has 77 to 83 cells and allows six instructions per warrior. Imp Ring loads at 0 and acts first. The other warrior jumps in place at 40. The trial ends when the last Imp stops or after turn 13. Turn 1 is engine cycle 0.

### 7. Can one hit stop all three Imps?

Choose **Help → Can one hit stop all three Imps?**, use the Field Guide or continue from experiment 6. Allow ten minutes. The [browser experiment, worksheet and teacher notes](https://lcww1.github.io/core-war-support/hit.html) also work without the app.

1. **Watch both moves.** Follow the target cell before either warrior moves, after Imp Ring copies and at the end of the turn. Click an answer or press **1**, **2** or **3**, then **Return** to continue after a correct prediction.
2. **Compare the queues.** Use **Start**, **Previous**, **Next** and **Last** to replay unlocked turns. Check cell 58 after turn 8 in two trials. Count how many processes are left each time.
3. **Try a different shot.** Choose a target. Use the minus and plus buttons or **[** and **]** to change the firing turn. Predict Early, Hit or Late. Choose **Last** to see whether anyone survives.

Imp Ring loads at 0 in an isolated 80-cell core. One Shot loads at 40, acts second and fires once. The trial ends when the last Imp stops or after turn 13. Turn 1 is engine cycle 0.

### 8. Can one bit win four rounds?

Choose **Help → Can one bit win four rounds?**, use the Field Guide or continue from experiment 7. Allow ten minutes. The [browser experiment, worksheet and teacher notes](https://lcww1.github.io/core-war-support/bit.html) also work without the app.

1. **Compare two rounds.** Check who goes first, then look at the three events at the target. Click an answer or press **1**, **2** or **3**. Press **Return** after a correct prediction to continue.
2. **Follow the bit.** Use **Start**, **Previous**, **Next** and **Last** to replay the rounds you have unlocked. The Out value in one round becomes In for the next. One Bit adds In to its base turn to decide when to fire.
3. **Plan a match.** Choose Fixed or Flip, a target and a base turn. The minus and plus buttons or **[** and **]** change the base. Predict the number of wins to reveal all four rounds. Try to win four times at each target.

The lesson runs isolated matches in an 80-cell core with Imp Ring at 0 and One Bit at 40. The starter alternates. Each round lasts up to 13 turns. Each new match starts with 0 in private P-space slot 1.

## Quick start

The app opens into a loaded battle — Dwarf vs. Imp, paused at cycle 0.

1. Press **Space** to run, **`.`** to step one instruction.
2. Watch the decode line under the core narrate each instruction with its resolved addresses.
3. Click any cell to inspect it. Click a warrior in the roster to select it everywhere.
4. Edit either warrior's code in the right-hand editor, then press **⌘R** — the battle reloads with your change, same seed, in under a second. That loop is the whole point.

## The window

- **Left sidebar — setup and status.** Battle presets (Standard 8000-cell core, Tiny 800, Nano 80), placement mode, seed, pause conditions, the P-space toggle, Match controls, and the warrior roster (up to eight, each with its colour, live process count and status icon). *Everything here applies at the next Load/Reset.*
- **Centre — the battle.** Transport bar, the core grid, ownership strip, timeline scrubber, decode line.
- **Right — editor and inspector.** The selected warrior's source (syntax-highlighted, errors underlined as you type; toggle Source/Assembled with **⌘⌥A** to see the canonical load-file form), and below it the inspector (Cell / Watch / Warriors / Why it died). Starting a source with `;redcode-88` applies strict ICWS'88 validation to that warrior, and `;redcode-84` applies Dewdney's 1984 book dialect (see *Reading Dewdney*) — shown as an **'88** or **'84** badge in the roster and Library.
- **The Library window (⌘⇧L)** — scenarios, the seven annotated classics, template generators with knobs, and the Field Guide. Loading from the Library drops ordinary editable Redcode into a warrior slot and returns you to the battle. **⌘N** starts a warrior from scratch. **⌘S** saves the selected warrior as a plain .red file in **My Warriors**. The sandboxed Mac app keeps this library in its own container.
- **⌘⇧F** clears the side panels for pure battle viewing.
- The workspace remembers buffers, rules, roster, seed and preferences. It reopens at cycle 0. **Unsaved** means a warrior still needs a library save. **Edited** means it differs from the loaded program. Reset only clears the latter.
- **File → Recover Draft** reopens an unsaved warrior displaced by a replacement, removal or scenario. The recovered text gets a new slot. **File → Save Warrior As Copy** (⇧⌘S) makes a separate file. Use it if another slot or an external editor changed the original.
- If the workspace is invalid or belongs to a newer release, Core War preserves the original and uses a recovery file. If both files are unreadable, the sidebar warns that autosave is off. Save each buffer to the library.
- Curated scenarios use Standard rules and random placement with a tested seed. Custom pairings keep your current settings.

## Workspace conflicts

If another copy of Core War is saving, try saving again after it finishes. If the workspace has already changed, autosave stops to protect the other version. Keep the window open, save your changed warriors as separate copies or export them, then reopen Core War. If Core War reports that both versions were saved, look for **Conflicting copy** in the backup list under **File → Import Earlier Setup**. Check that you have selected the version you want before restoring it.

In the sandboxed app, **Help → Privacy Policy** explains where the files live. Use **Show Data Folder** there to locate them in Finder.

## Bring in an earlier setup

In the sandboxed Mac app, choose **File → Import Earlier Setup…**. You can bring in the workspace, the warrior folder or both. The original files stay in place. Quit the earlier app first if you want the latest edits.

1. Click **Choose JSON…**, then press **⇧⌘G** in the file picker. Paste `~/Library/Application Support/Core War` and select `workspace.json`. If the earlier app was using its recovery file, choose `workspace.recovery.json` instead.
2. Click **Choose Folder…** and select `~/Documents/Core War`. A preview counts the warriors and any slots that could not be linked to files. If you moved a file, the slot keeps the text embedded in the workspace.
3. Choose **Import Setup…** and confirm **Back Up and Import**. The roster, rules, preferences, watches and draft text return at cycle zero. Your current timeline and match results close. If you chose only a folder, **Copy Warriors** leaves the current battle alone.

To undo a change of workspace, reopen **File → Import Earlier Setup…** and select **Use a previous local setup**. Choose a timestamp and confirm the import. Backups include the text in open editors. Restoring a setup leaves the library files in place.

## Exchange Redcode

- **File → Import Redcode… (⌘O)** copies one or more UTF-8 `.red` files into My Warriors and opens the Library. Use **Load into…** to choose a slot. You can import unfinished code and repair it later.
- **File → Export Warrior… (⇧⌘E)** exports the current editor source, including unsaved changes. **Export…** in the Library exports that entry’s saved source. Neither action changes the destination of the next ⌘S.
- A matching filename and identical bytes reuse a library copy. A different version gets a numbered name such as `Imp-2.red`. A later ⌘S updates the local copy. Export explicitly to share changes.
- Folder imports inspect visible `.red` files directly in the selected folder. The app reports skipped links, binary files and unreadable text. The limits are 1 MiB per warrior, 1,000 files and 32 MiB per batch, and 32 MiB for an external workspace.

## Controls & keys

The core view owns the bare keys — click it once, then:

| Key | Action | | Key | Action |
|---|---|---|---|---|
| Space | run / pause | | ⌘R | load current editor buffers and settings |
| `.` or → | step one instruction | | ⌘⇧R | new seed |
| `,` or ← | step **backwards** | | ⌘⏎ | run to the end |
| `>` | step one full cycle | | ⌘⇧L | Library window |
| `[` / `]` | speed down / up | | ⌘⌥A | Source/Assembled toggle |
| ⌘1–⌘8 | select warrior directly | | ⌘⇧] / ⌘⇧[ | next / previous warrior |
| ⌘⌥R | grid / ring view | | ⌘G | go to cell |
| ⌘⇧I | guided lesson | | ⌘⇧F | battle focus |

Step Cycle stops at the next cycle boundary or an earlier pause condition. **Pause at cycle** stops before the first instruction of the requested cycle. A target you have already reached pauses immediately and clears itself.

The speed slider runs from 1 instruction/second to Max (unthrottled). The flag menu in the transport bar holds pause conditions: pause on elimination (on by default), stasis detection, and watchpoint clearing.

## Keyboard and accessibility

- **⌘G** pauses playback and opens the Cell inspector, including from Battle Focus. Enter an address and press **Return**. **⌘[** and **⌘]** move to the previous and next cells and wrap around the core. Each nearby row selects a cell and describes its instruction and owner.
- The board gives a compact summary of the next turn and pinned cell. A white outline and an arrow show the selection. **W1**, **W2** and the other numbers identify warriors in roster order. The roster also shows the number of processes and a heart or a cross for status.
- **⌥⌘T** pauses and focuses the timeline once you have recorded a step. Use **←** and **→** to review recorded history. **⌥⌘B** moves focus to the board, where **→** can also execute new instructions. The timeline reports the viewed instruction, recorded length and cycle.
- With VoiceOver, the cell inspector names addressing modes aloud. For example, the two operands of MOV.I $2, @2 are “direct 2” and “B indirect 2”. In the lesson, use the number keys for predictions and replay, then **Return** to continue.
- **Reduce Motion** suppresses expanding rings, flashes and pulsing highlights. **Increase Contrast** brightens trails and strengthens the selection outline. **Differentiate Without Colour** labels queue heads, shows each warrior’s cell count above the timeline and gives each process graph a distinct line pattern. In the grid, W1 has a solid fill and W2 has a square mark. The remaining warriors use combinations of marks. Use **⌘G** to identify an exact cell, especially in the ring view where individual cells can be smaller than a pixel.

## Reading the core

- **Cell colour** identifies the last warrior to write there. A cell you edit appears grey and counts towards no warrior until the next write. Cells flash bright when written and settle to a steady tint. The thin strip above the timeline shows each warrior's share of the core.
- **White-cored dots** are processes; the white-haloed dot is next to execute. Coincident processes (it happens — see *Imp endgames* below) fan out side by side.
- **Ring view (⌘⌥R):** the same cells laid out on one closed circle — address 0 at 12 o'clock, addresses running clockwise. The torus is no longer a metaphor: an imp crossing the wrap just keeps walking, and operand lines become straight chords across the disc. Nano shows individual beads; on Tiny and Standard, cells render as radial stripes of a thick annulus — an aggregate view of trails and coverage (individual cells are sub-point on Standard, so clicking there is approximate; the grid remains the precision-picking layout).
- **Coloured outlines** are reads — scanner sweeps shimmer. **Red flashes** are process deaths. **Yellow brackets** are your watchpoints; the **white outline** is the inspected cell.
- While stepping, **lines connect the executing cell to its resolved A and B operands** — addressing modes drawn spatially, matching the decode line's text.
- On Tiny cores, owned cells show opcode glyphs (✕ DAT, ▸ MOV, ⑂ SPL, ↑ jumps); at larger sizes, Nano cells show the opcode, modifier and both values.
- **Can't find a warrior?** Click its roster row (or press its ⌘number): rings pulse at every one of its processes.

## Time travel

The sandbox records up to 1,500,000 steps. At the limit, playback pauses and you can still rewind. Drag the **timeline scrubber** to any moment — ownership, processes, everything re-materialises. Ticks mark eliminations (in the victim's colour); diamonds mark pokes. Because the simulation is deterministic, resuming from anywhere replays the identical future: scrub back and press play to rewatch. Step backwards with `,`.

## Inspecting and intervening

- **Cell tab:** disassembly, provenance ("last written by Dwarf at c1,204") with a **Jump** button to that moment, a watch toggle (pauses the run when anyone writes the cell), and the **poke editor** — rewrite any cell in place while paused. Poking branches the timeline: history before the edit stays scrubbable; the future re-runs from your change. Unwritten cells inside a warrior's load span also name the **source line** that produced them — **Show** reveals it in the editor, and the editor's caret lights up its cell on the grid in return (both stand down if the buffer has been edited since the load).
- **Warriors tab:** status, metadata, the process-count sparkline (the chart that narrates replicator fights), P-space contents, and per-warrior placement pins for controlled experiments (deliberate overlap is allowed — the app warns and proceeds).
- **Why it died tab:** opens on elimination when Pause on Elimination is on. Cause, the victim's final trail, who last wrote to the fatal cell — and, when the victim was *steered* into its death by an overwritten cell (a control-flow hijack), who rewrote that cell — with **Jump to the kill**, **Jump to the plant**, and **Jump to the hijack**.

## Matches and P-space

Choose a round count and press **Run Match**. Placement pins apply only to single battles. The match uses the source and settings as they were when you started it. The first mover rotates and each round gets its own placement seed. The assembler sees the chosen count in ROUNDS. Single-battle validation uses 1.

Each round has a replay button. The number shows the winner’s roster slot and **=** marks a tie. Select a round to restore its rules, code, placements, first mover and incoming P-space. Current edits stay in the editor. **Rewatch** rewinds the recorded timeline, including any pokes. **Reset** loads the current buffers with the current settings. The master seed stays separate from the recorded round seed.

**P-space** (toggle in the Battle section) is per-warrior memory that persists *between rounds*: `STP` writes it, `LDP` reads it, and **cell 0 holds the previous round's result** (number of survivors if the warrior lived, 0 if it died). It's how a warrior notices it lost and switches strategy next round.

## The rules, precisely

Each cycle, every living warrior executes one instruction from its process queue. `SPL` forks a new process; processes share the warrior's one-instruction-per-cycle budget, so population buys resilience, not speed. Executing `DAT` or dividing by zero kills the process; an empty queue eliminates the warrior. Draws happen at the cycle limit — or earlier if **stasis detection** proves the battle state repeats exactly, which is a mathematical guarantee of a tie (the banner explains, with a per-warrior report of who is really executing whose code).

The proof has a softer companion: when every surviving army is saturated at the process cap and nothing has died for 5,000 cycles, an **advisory stalemate hint** notes that the fight is almost certainly headed for the tie — a heuristic, not a proof (a scanner can still land a lucky bomb), so the round keeps running; dismiss it or fast-forward with ⌘⏎.

### Imp endgames (a field taxonomy)

A process that executes the Imp’s copy instruction will copy it again. Two warriors that keep copying until the cycle limit tie. Here are three patterns to look for.

- **Tandem at distance** — two imps chasing a fixed gap apart, painting the ring in two colours.
- **Gap-one tandem** — the trailing imp repaints every cell one cycle after the leader: the leader's colour is nearly invisible. (The locate pulse exists for exactly this.)
- **Perfect lockstep** — converter and converted riding the *same cell*, markers fanned side by side.

## Tips

- Repeat a battle with identical code, roster order, rules, placement mode, pins and seed. The command-line option `--round-seed 42` reproduces sandbox seed 42 for one unpinned battle. `--seed 42` starts the match seed stream.
- **Templates** are the lab bench: change one knob (a bomber's stride, say 4 vs 5) and fight the same opponent to see *why* the parameter matters.
- Warriors that only exist in **b-field-zero cells are invisible to B-scanners** — try hiding from Seeker.
- Reading order for the curriculum: Imp → Dwarf → Gemini → Mice → Seeker → Fang → Imp Ring. Each annotation says what to watch.

## Reading Dewdney (1984 Redcode)

*The Armchair Universe* and Dewdney's 1984–85 Scientific American columns use an earlier, smaller Redcode than this app's ICWS'94. Most differences are cosmetic; three are traps. This table is the key for typing book listings into a modern warrior slot.

| 1984 (as printed) | ICWS'94 | Notes |
|---|---|---|
| `MOV A B` | `MOV` | A direct move copies a whole cell. Here `MOV #n, t` changes only the B-field. A jump stays executable. |
| `ADD A B` | `ADD` | Adds into B. (Whole-word in 1984 — see below.) |
| `SUB A B` | `SUB` | As ADD. |
| `JMP A` | `JMP` | Unchanged (single operand). |
| `JMZ A B` | `JMZ` | Same polarity: jump to A if B is zero. |
| `JMG A B` | `JMN` | The column says "greater than zero", but values are stored unsigned — read it as non-zero. |
| `DJZ A B` | — | Decrement B, jump to A on zero: a DJN with the test inverted. Hand-port as `SUB #1, c` then `JMZ t, c` (two instructions — the atomic decrement-and-test is lost). |
| `CMP A B` | `SNE` | Skips when **unequal** — the trap; see below. |
| `DAT B` | `DAT` | One operand; executing it kills the process. |
| `SPL A` | `SPL` | Arrives in the March 1985 chapter; same meaning as today. |
| `#`, bare, `@` | `#`, `$`, `@` | Bare numbers are direct (PC-relative); `@` is B-field indirect. No `<` predecrement and no `.AB`-style modifiers — both arrived with ICWS'86/'88. |

**The CMP trap.** 1984 CMP skips the next instruction when its operands are *not* equal — today's SNE. ICWS'88 flipped the polarity to skip-on-equal, and '94 renamed that flipped op SEQ. A book CMP typed into a '94 warrior therefore skips exactly when you expect it not to — the classic way a ported Gemini dies in its second generation.

**Whole words vs fields.** 1984 arithmetic changed an entire memory word at once; '94 works on the A- and B-fields an instruction's modifier selects. The two agree whenever the target is a DAT (its other fields are zero) — which covers nearly every book listing. They part company when ADD or SUB lands on a live instruction: 1984 would scramble its opcode too. This app stays field-wise.

**Three Marks — when does CMP skip?** In *Reading Dewdney* choose **Try this example**. Run this five-cell exercise alone. Predict how many times MOV writes 37 before the process stops.

```text
;redcode-84
;name Three Marks
;author Core War project
;origin Field Guide exercise written for this app to demonstrate CMP.
MOV #37, @3
ADD #8, 2
CMP 1, #33
DAT 9
JMP -4
```

The DAT at offset 3 holds a pointer. The first write goes to offset 3 + 9 = 12. Each ADD advances the pointer by eight. CMP skips over DAT while the pointer differs from 33, so JMP returns to MOV. After writes at offsets 12, 20 and 28 the pointer reaches 33. Execution falls through to DAT and stops.

Change just the header to `;redcode-94` and reassemble. The new CMP skips on equality, so you get only one mark. Replace `CMP 1, #33` with `SNE.B $1, #33` to recover all three.

| Source | What runs |
|---|---|
| `;redcode-94` or no header | ICWS ’94-based instructions and modifiers. Enable P-space for LDP and STP. |
| `;redcode-88` | Restricted mnemonics and addressing. Set the start with `END label`. Strict ’88 rejects `ORG`. |
| `;redcode-84` | Historical adapter with CMP skipping on inequality, DJZ and JMG. Arithmetic still operates on fields. pMARS has no direct DJZ or JMG opcode. |

EQU accepts a single-line expression or operand. Substitution happens before arithmetic. With `dist EQU 2+3`, the operand `#2*dist` gives 7. Use `dist EQU (2+3)` to get 10. Shared P-space via PIN is unavailable.

### Repeat instructions with FOR and ROF

Paste this into a new warrior. Choose **Assembled** and look for three data cells followed by one jump.

```redcode
;name Numbered cells
ORG spin
i FOR 3
cell&i DAT #i, #CURLINE
ROF
spin JMP spin
```

The counter `i` starts at 1. The names become `cell01`, `cell02` and `cell03`. The second field counts earlier instructions, starting at 0. Change 3 to 0 to leave just the jump. The **Source** view keeps your loop intact. Several cells can point back to the same source line.

Use earlier labels and definitions in a repeat count. A condition such as `FOR CORESIZE == 8000` emits its body once when true and skips it when false. Put file headers above the loop. The assembler limits nesting to 16 levels, each count to 1,024 and the whole expansion to 8,192 visits or 512 KiB of line content. The battle’s warrior length limit still applies.

## Warrior credits

The bundled sources use `;author` for the teaching edition and `;origin` for the design or historical example. These comments travel with exported source. A blank warrior has no prefilled author. Existing files and drafts keep their own bylines.

| Warrior | Origin of this edition |
|---|---|
| Imp | ICWS ’94 adaptation of the one-instruction program introduced in [A. K. Dewdney’s May 1984 column](https://corewar.co.uk/dewdney/1984-05.htm). |
| Dwarf | Four-step bomber adapted from [Dewdney’s five-step example](https://corewar.co.uk/dewdney/1984-05.htm). |
| Gemini | Teaching variant of [Dewdney’s copying routine](https://corewar.co.uk/dewdney/1984-05.htm) with an indirect jump through the destination pointer. |
| Mice | Reconstruction inspired by Chip Wendell’s [1986 tournament winner](https://corewar.co.uk/icwt1986.htm). |
| Seeker | The project’s example of a B-field scanner. |
| Fang | The project’s example of a vampire that lays jump traps. |
| Imp Ring | The project’s three-point launcher illustrates the [imp ring introduced by Anders Ivner in 1992](https://corewar.co.uk/tcwn/tcwn18.htm). |

## About

Built as a personal learning tool. Engine semantics follow the ICWS'94 draft standard (with ICWS'88 and Dewdney 1984 assembler modes), verified empirically against pMARS 0.9.2 and 0.9.4. A. K. Dewdney and David Jones developed Core War. [Dewdney’s account](https://corewar.co.uk/dewdney/1984-05.htm)
