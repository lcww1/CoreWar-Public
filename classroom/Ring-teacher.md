# How do three Imps form a ring?

**Core War computing course · Experiment 6 · Teacher notes · 10 minutes**

[Open the browser experiment](https://lcww1.github.io/core-war-support/ring.html), choose **Help → How do three Imps form a ring?** in the Mac course edition, or use one [worksheet](Ring-student.md) and pencil per pair.

**Learning goal** — Distinguish the distance an instruction is copied from the distance a process moves. Explain why three copies need to cover one lap plus one cell.

## 0–2 min · Assign two jobs

One student keeps the queue. The other writes each copy on the ring. The three Imps are processes of one warrior, so only the first one in the queue runs each turn. After the launcher, the queue is 57 → 4 → 31. Cells 57, 31 and 5 hold MOV. Cell 4 holds a jump. Cell 58 holds DAT.

Ask whether the jump at 4 will run. Let the partners disagree until they replay turn 5. The first Imp replaces the jump before the second can read it.

## 2–5 min · Trace the copies

| Turn | Cell running | Copy lands at | Queue after the move |
| --- | --- | --- | --- |
| 5 | 57 | 57 + 27 − 80 = 4 | 4 → 31 → 58 |
| 6 | 4 | 4 + 27 = 31 | 31 → 58 → 5 |
| 7 | 31 | 31 + 27 = 58 | 58 → 5 → 32 |

On turn 8 the first Imp runs MOV at 58, written by the third at 31. If a student moves a process by 27, ask them to point to the copy and then to the process that made it. After three more turns the queue is 59 → 6 → 33. Cell 59 runs on turn 11.

## 5–8 min · Add one cell

Switch to 81 cells, keeping spacing 27. The first address changes because the launcher counts back 27 places from 4. The queue is 58 → 4 → 31. The first process moves to 59. The three copies go 58 → 4 → 31 → 58, exactly one lap. The last copy arrives one cell short.

On turn 8 DAT at 59 stops the first Imp, leaving two. The MOV already at 5 lets the second write to 32. The third can run there once more. They stop at 6 on turn 11 and 33 on turn 12. Use Last to confirm the empty queue.

## 8–10 min · Generalise and test

For the spacings in this experiment, 3 × spacing = core size + 1. Three copies need to arrive one cell ahead of where the first Imp started.

| Spacing | Three copies travel | Core size |
| --- | --- | --- |
| 26 | 78 | 77 |
| 27 | 81 | 80 |
| 28 | 84 | 83 |

At spacing 27, compare 79 cells (Long), 80 (Exact) and 81 (Short). The working rings keep all three processes through turn 13. A stationary second warrior at 40 also survives, so the outcome is a tie.

**Extension** — In 8,000 cells the spacing is (8,000 + 1) ÷ 3 = 2,667. Ask students to explain the extra one before calculating. The 80-cell lesson allows six instructions, one more than the app’s Nano preset.
