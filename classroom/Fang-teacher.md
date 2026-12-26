# How does Fang trap an Imp?

**Core War computing course · Experiment 5 · Teacher notes · 10 minutes**

[Open the browser experiment](https://lcww1.github.io/core-war-support/fang.html), choose **Help → How does Fang trap an Imp?** in the Mac course edition, or give each pair the [worksheet](Fang-student.md) and a pencil. No prior Redcode needed.

**Learning goal** — Predict what a process will read when two programs share memory. Use the order of moves and the next address as evidence.

## 0–2 min · Aim the jump

Ask which number tells Fang where to write and which tells Imp where to go. The pointer starts at 7. With stride 11 the targets are 18 and 29. The jump at 29 needs an offset of 1 − 29 = −28. Check by adding it back to 29.

## 2–6 min · Make the order visible

Draw cells 28 to 31. For each start, mark start + 8 and fill through that cell with MOV. Have Fang write JMP at 29. Only then may Imp read aloud and act. Reset between trials. In the last step of the interactive lesson choose stride 11, predict and compare turns 8 to 10.

| Imp start | Cell read | Imp runs | Left at 29 | Imp next | Result |
| --- | --- | --- | --- | --- | --- |
| 20 | 28 | MOV | MOV | 29 | Erase |
| 21 | 29 | JMP | JMP | 1 | Trap |
| 22 | 30 | MOV | JMP | 31 | Past |

**Ask** — If JMP is still at 29, do we know Imp ran it? Starts 21 and 22 leave identical contents there. Only start 21 puts 1 at the front of Imp’s queue. At start 20, Imp erases the jump on turn 9 and runs MOV at 29 on turn 10.

## 6–8 min · Whose turn is it?

On turn 10, Imp runs Fang’s SPL at 1. The processes belong to the warrior executing the instruction. Imp’s queue is 2 → 1, parent first. Each warrior gets one instruction per turn, even with several processes.

On turn 11 both warriors run ADD at 2. Fang moves the pointer from 29 to 40. Imp’s parent moves it to 51. Imp’s child is now first in line, giving 1 → 3. All 21 trials end in a tie after 14 turns. A catch changes control flow without eliminating Imp.

## 8–10 min · Predict a new start

The second target is 7 + 2 × stride. The cell Imp reads on turn 9 is start + 8. Set them equal. The catching start is 2 × stride − 1. Strides 11, 12 and 13 give targets 29, 31 and 33 and starts 21, 23 and 25. One cell lower, Imp erases the jump. One higher, it has passed it.

**Extension** — Use stride 11 and start 21. On turn 13 Fang prepares JMP −50, but Imp runs MOV.A at 3 and restores +1. On turn 14 Fang writes JMP +1 at 51. A process running that jump would go to 52. Ask students to explain the difference between the pointer and the jump distance.
