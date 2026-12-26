# Can one hit stop all three Imps?

**Core War computing course · Experiment 7 · Teacher notes · 10 minutes**

[Open the browser experiment](https://lcww1.github.io/core-war-support/hit.html) or choose **Help → Can one hit stop all three Imps?** in the Mac course edition. The [worksheet](Hit-student.md) also works with three slips of paper and a pencil.

**Learning goal** — Use the order of reads and writes to explain why the same final instruction can leave different numbers of processes alive. Trace the effect of a missing copy.

## 0–2 min · Predict before running

Give one partner three slips marked 31, 58 and 5 in that order. The other records memory. An Imp runs first. MOV copies itself 27 cells ahead in an 80-cell core and sends the process to the back at its old address plus one. Running DAT removes just that slip. One Shot acts second and writes DAT to the target only once.

Reset after turn 6 for each trial. MOV is at 31 and 5. DAT is at 58, 32, 59, 6 and 33. Ask for a prediction before showing the moves. A turn 6 shot has already landed.

## 2–5 min · Same cell, different histories

| Shot at 58 | 58 at end of 7 | Imp runs on 8 | 58 at end of 8 | Imps left after 8 |
| --- | --- | --- | --- | --- |
| 6 · Early | MOV | MOV | MOV | 3 |
| 7 · Hit | DAT | DAT | DAT | 2 |
| 8 · Late | MOV | MOV | DAT | 3 |

Pause on turn 7 of the hit. Cell 58 changes **DAT → MOV → DAT**. All three slips are still waiting. Ask which event removes a slip. The first Imp runs DAT on turn 8. In the late trial it has already run MOV before the shot arrives. Compare the queues **5 → 32** and **5 → 32 → 59**. The last value in memory hides the order of events.

## 5–8 min · Follow the missing copies

Use the shot at 58 on turn 7. Choose Previous twice from turn 12 to see two Imps waiting on DAT.

| Turn | Cell running | Instruction | Copy lands at | Queue after turn |
| --- | --- | --- | --- | --- |
| 9 | 5 | MOV | 32 | 32 → 6 |
| 10 | 32 | MOV | 59 | 6 → 33 |
| 11 | 6 | DAT | — | 33 |
| 12 | 33 | DAT | — | Empty |

Cell 5 held a spare MOV from the launcher. Cell 59 receives MOV, but the process that would have gone there stopped at 58. Nobody runs at 59 to supply 6 because 59 + 27 wraps to 6. The Imp at 6 stops without supplying 33. Ask students to identify which of the three stops came directly from the shot.

## 8–10 min · Change one thing

**Move the target** — On turn 8 a shot at 5 hits. The Imp at 5 stops on turn 9, then 32 and 59 stop on turns 10 and 11. For 32, fire on turn 9. The last Imp stops on turn 12.

**Check the rule** — In these trials fire just after the copy and before the read. Targets 58, 5 and 32 need shots on turns 7, 8 and 9 respectively. Among 21 trials, three shots stop the ring. The other 18 tie at the 13-turn limit.

**Exit answer** — If One Shot went first, fire on turn 8 at 58. A turn 7 shot would now be repaired later that turn. Accept an explanation that puts the shot between the copy from 31 and the read at 58.
