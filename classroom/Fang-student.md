# How does Fang trap an Imp?

**Core War computing course · Experiment 5 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Try the browser experiment](https://lcww1.github.io/core-war-support/fang.html), choose **Help → How does Fang trap an Imp?** in the Mac course edition, or use a pencil and this sheet.

## 1. Aim the jump

Fang and Imp share a memory. Each turn, Fang acts first. Imp then reads its next cell and runs whatever is there.

A pointer in cell 0 starts at 7. Fang adds 11 before each throw. The first jump lands at 18 on turn 4. Fang throws again on turn 9. A JMP counts from its own cell. Aim it at the pit in cell 1.

- Second target = 18 + 11 = ______
- Signed jump distance = 1 − target = ______

## 2. Play turn 9 three times

One partner plays Fang, the other Imp. Draw four boxes labelled 28, 29, 30 and 31. Start each trial with MOV in every box up to and including Imp’s current cell. Leave the rest empty.

1. Mark Imp’s current cell. It has already taken eight steps, so add 8 to its start.
2. Fang writes JMP at 29. Imp reads its marked cell **after** the write.
3. If Imp reads MOV, it copies MOV one cell ahead and goes there next. If it reads JMP, it goes to 1 next. Record what is left after both moves. Reset the boxes for each new start.

| Imp start | Cell read | Imp runs | Left at 29 | Imp next |
| --- | --- | --- | --- | --- |
| 20 | | | | |
| 21 | | | | |
| 22 | | | | |

Two trials leave JMP at 29. How can you tell which one caught Imp?

____________________________________________________________________

## 3. Follow the process

In the caught trial, Imp runs SPL in the pit on turn 10. The parent continues at 2. A new child waits at 1. Put the parent first. Both processes take turns in the queue of the warrior that ran SPL.

- Whose queue? ______   Next two addresses ______ → ______
- On turn 11, Fang and then the parent both add 11 to the same pointer. 29 → ______ → ______

## 4. Set a new trap

Change the stride from 11 to 12. The pointer still starts at 7. Find the one start that puts Imp on the second jump as Fang writes it. Test it, then try a start one cell lower.

Second target ______   Catching start ______   What changes one cell lower? ____________________
