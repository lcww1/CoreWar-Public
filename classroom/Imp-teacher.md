# Can an Imp be everywhere at once?

**Core War computing course · Experiment 2 · Teacher notes · 10 minutes**

**Aim** — Distinguish a copy in memory from a process, trace a first-in, first-out queue and explain concurrency through interleaved turns.

**Set up** — One worksheet per pair. Give A and B a slip of paper each. Write the next cell on the slip and move it to the back after each move. Use paper alone, the [browser experiment](https://lcww1.github.io/core-war-support/imp.html) or **Help → Can an Imp be everywhere at once?** in the Mac course edition.

## 0–2 minutes · Count the runners

After four turns there are four MOV cells and one process, A at 4. Ask pupils to point to the waiting runner. Every copy contains the same instruction. Only an entry in the queue can take a turn.

## 2–7 minutes · Share the turns

The Imp team gets one instruction per cycle. SPL puts the parent’s continuation at the back, followed by the child. After turn 2, keep both slips even though they have the same address.

| Turn | Who runs? | Cell written | Queue afterwards, front first |
| --- | --- | --- | --- |
| 1 | A | none | A1, B2 |
| 2 | A | 2 | B2, A2 |
| 3 | B | 3 | A2, B3 |
| 4 | A | 3 | B3, A3 |
| 5 | B | 4 | A3, B4 |
| 6 | A | 4 | B4, A4 |

B survives because A replaced DAT at 2 with MOV before B read it. With SPL $3, B reaches untouched DAT at 3 on turn 3. B stops and A takes every remaining turn. After six turns the furthest MOV is at 6 for JMP $1, 4 for SPL $2 and 5 for SPL $3.

**Misconception** — “Two processes get two turns.” Have the pair pass a single token. They make progress concurrently by taking turns. One warrior still gets one instruction per cycle.

## 7–10 minutes · Save Clock

Imp acts before Clock each cycle. At 8, Clock runs DJN to count down. On zero it moves to 9 to run DAT next turn. Replacing DJN on the final tick saves Clock immediately. A write to 8 one turn later misses.

| Launch | Earliest rescue turn | Nine ticks |
| --- | --- | --- |
| JMP $1 | Turn 8 | Clock copies |
| SPL $2 | Turn 13 | Clock stops |
| SPL $3 | Turn 9 | Clock copies |

Saving Clock produces a tie at 20 turns. If Clock stops, Imp wins. The rescue is the class challenge. The experiment uses 80 cells and numbers turn 1 as engine cycle 0. The browser stops the trace at the decisive turn. The Mac runs the full battle. All 21 outcomes match pMARS.

**Exit answer** — B writes to 3 on turn 3. A repeats that write on turn 4. With B gone, A reaches new cells on every later turn. The delay comes from duplicated work and a shared turn budget.

**Extension** — Try SPL $2 with 12 ticks, then 13. Both runs write to 8 on turn 13. Ask which cell Clock is about to run in each case. With 12 ticks it is already at 9. With 13 it still runs 8.
