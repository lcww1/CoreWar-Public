# Can one hit stop all three Imps?

**Core War computing course · Experiment 7 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Open the browser experiment](https://lcww1.github.io/core-war-support/hit.html), choose **Help → Can one hit stop all three Imps?** in the Mac course edition, or use just this sheet.

## 1. Set up two records

One warrior has three processes called Imps. One Shot, its opponent, can write DAT to one target just once. Predict which shot at cell 58 will stop an Imp. Circle a turn before you try it.

**6  /  7  /  8**    Why? __________________________________________________

Reset after turn 6 for each trial. The queue, next to run first, is **31 → 58 → 5**. Cells **31 and 5** hold MOV. Cells **58, 32, 59, 6 and 33** hold DAT. A turn 6 shot at 58 has already landed.

1. **Queue keeper** — Read the instruction at the front address. For MOV, send that address plus one to the back. For DAT, remove that Imp.
2. **Memory keeper** — For MOV, write MOV 27 cells ahead of the address that ran. Wrap at 80. Then, if this is the firing turn, write DAT at the target. Writing leaves the queue alone.

## 2. Fire at cell 58

On turn 7 the Imp at 31 copies MOV to 58. On turn 8 the next Imp reads 58 before One Shot moves. Fill one row per trial. Reset each time.

| Shot on turn | 58 at end of 7 | Imp runs on 8 | 58 at end of 8 | Imps left after 8 |
| --- | --- | --- | --- | --- |
| 6 | | | | |
| 7 | | | | |
| 8 | | | | |

Which two rows end with DAT at 58? Why are the counts different?

________________________________________________________________________

## 3. Follow a single hit

Use the turn 7 shot. After turn 8 the queue is **5 → 32**. Cell 5 still holds a spare MOV from the launcher. Follow the queue until it is empty. Write a dash when there is no copy.

| Turn | Cell running | MOV or DAT | Copy lands at | Queue after turn |
| --- | --- | --- | --- | --- |
| 9 | 5 | | | |
| 10 | | | | |
| 11 | | | | |
| 12 | | | | |

Who would have supplied cell 6? Why does cell 33 also go without a copy?

________________________________________________________________________

## 4. Move the target

Keep the shot on turn 8 but aim at **5**. Reset to the same turn 6 queue. On turn 8, 58 copies MOV to 5. Does the shot now hit? ______ When does the last Imp stop? ______

With the ring intact, 32 runs on turn 10. Fire at 32 on turn ______ to break the ring.

**Exit question** — If One Shot went first each turn, when should it fire at 58? Explain.

________________________________________________________________________
