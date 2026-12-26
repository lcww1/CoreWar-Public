# How do three Imps form a ring?

**Core War computing course · Experiment 6 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Open the browser experiment](https://lcww1.github.io/core-war-support/ring.html), choose **Help → How do three Imps form a ring?** in the Mac course edition, or use just this sheet.

## 1. Set up the ring

Three processes called Imps take turns. Draw a circle with 80 marks numbered 0 to 79 clockwise, starting at the top. Mark 57, 4 and 31. This is the queue after four turns, next address first.

- **Queue keeper** — Take the first address. If the Imp runs MOV, add one to that address and put it at the back of the queue.
- **Memory keeper** — MOV copies itself 27 cells clockwise. Add 27 to the address that ran. Subtract 80 if the sum reaches 80. Replace whatever is there with MOV.

Start with MOV at 57, 31 and 5, a jump at 4 and DAT at 58. Running DAT stops a process. A cell can change while its process waits.

## 2. Trace the next three turns

Draw an arrow for each copy. Record the queue after the move. Read each instruction only when its turn comes.

| Turn | Cell running | Copy lands at | Queue after the move |
| --- | --- | --- | --- |
| 5 | 57 | | ___ → ___ → ___ |
| 6 | 4 | | ___ → ___ → ___ |
| 7 | 31 | | ___ → ___ → ___ |

What runs at 58 on turn 8? __________   Which cell wrote it? __________

Give each process one more turn. Which cell runs on turn 11? __________

## 3. Give the Imps one extra cell

Use 81 cells. Keep the spacing at 27. The launcher now leaves the queue 58 → 4 → 31. Put MOV at 58 instead of 57. Cell 59 contains DAT.

- Where does the first Imp wait after it runs at 58? __________
- Where does the third Imp’s copy from 31 land? __________
- Which instruction runs on turn 8? __________   How many Imps remain? __________

Why did adding space break the ring?

____________________________________________________________________

## 4. Find the working rings

Three copies must travel one lap plus one cell. Find the core size that works for each spacing, then check your predictions in step 6 or by multiplying.

| Spacing | Three copies travel | Core size |
| --- | --- | --- |
| 26 | | |
| 27 | | |
| 28 | | |

How far should one copy travel in an 8,000-cell core? __________
