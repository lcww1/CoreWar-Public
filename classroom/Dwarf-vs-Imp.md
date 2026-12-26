# Whose code is running?

## Student sheet · Five minutes

Two programs take turns in a ring of 8,000 memory cells. Each has one running process. Dwarf goes first in each cycle. Read these traces in order, or follow the lesson on a Mac.

- Imp has one instruction, MOV. It copies itself one cell ahead. The process runs that cell next.
- Dwarf writes a stop instruction, DAT, once every three turns. A process that runs DAT stops.

### 1. Predict the next two writes

Imp starts at 4291. Where will it write its first copy? Choose 4290, 4291 or 4292.

Dwarf writes its first DAT at 3420 and adds 4 each time. Which cell is next? Choose 3416, 3424 or 3420.

### 2. Read three turns at cell 6908

1. In cycle 2616, Imp writes MOV to cell 6908 and will run that cell on its next turn.
2. In cycle 2617, Dwarf writes DAT to cell 6908, replacing the copy.
3. In the same cycle, Imp runs the instruction in cell 6908.

Which instruction does Imp run? Who wins? Explain why the order of the turns matters.

### 3. Change one digit and predict the result

Change Dwarf’s step from 4 to 5. Keep the starting cells and turn order the same. What do you think will happen? Read the second trace to check your prediction.

1. In cycle 7121, Imp writes MOV to cell 3413, replacing Dwarf’s first instruction, ADD.
2. In cycle 7122, Dwarf runs cell 3413 and copies the instruction into 3414.
3. In the same cycle, Imp runs cell 3413 and copies the instruction into 3414 too.

Whose code do they both run now? Who is still alive if they keep copying?

---

## Teacher key · Seed 42

The goal is to distinguish a running process from the instructions in memory. Read the turns aloud in order with one learner per program. Pause before the second trace for predictions.

For a live replay on a Mac, open **Help → Dwarf vs Imp — Five-Minute Lesson** in Core War: Redcode Lab. Press 1, 2 or 3 to predict and Return to continue. The lesson sets up both runs.

### First minute · Predict

Imp writes to 4292 (4291 plus 1). Dwarf’s next target is 3424 (3420 plus 4). In the lesson these are choices 3 and 2. Ask which program gets to act between Imp’s turns.

### Next two minutes · Rewind

Dwarf wins at cycle 2617. Imp writes MOV to 6908. Dwarf replaces it with DAT before Imp can run the copy. When Imp fetches the instruction it finds DAT and its only process stops.

Replay **Imp’s write**, **Plant** and **Kill** with keys 1, 2 and 3. Ask what would happen if Dwarf wrote DAT just before Imp copied itself there. Imp would overwrite DAT and survive that turn.

### Last two minutes · Explain the tie

Choose **Change one digit**. Replace 4 with 5 and press Return. In cycle 7121 Imp overwrites Dwarf’s ADD. In cycle 7122 both processes run Imp’s MOV at 3413. They copy the same instruction into 3414 and continue together. Both are alive at the 80,000-cycle limit.

Ask what the scoreboard counts. A warrior survives if it still has a running process, even if its original instructions have been replaced.

### Extension · Why does five miss?

Count Dwarf’s DAT drops from zero. Call the drop number k. Imp advances three cells between drops. Compare each target with the cell Imp is about to run.

- At a step of 4, Dwarf targets 3420 plus 4 times k. Imp is about to run 4292 plus 3 times k. These coincide when k is 872, at cell 6908.
- At a step of 5, Dwarf targets 3421 plus 5 times k. To hit Imp, twice k would have to equal 871, allowing for complete laps of 8,000 cells. The left side is even and the right side odd. Adding or subtracting 8,000 preserves that difference.

Other starting positions can change the result.

Core War by A. K. Dewdney and David Jones. Activity by Liam Welsh.
