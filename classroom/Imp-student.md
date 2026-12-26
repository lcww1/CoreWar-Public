# Can an Imp be everywhere at once?

**Core War computing course · Experiment 2 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Try the browser experiment](https://lcww1.github.io/core-war-support/imp.html), choose **Help → Can an Imp be everywhere at once?** in the Mac course edition, or use just this sheet.

## 1. Count the runners

A process is a runner with a next cell to execute. Each turn, the Imp team runs one instruction. Start with process A at 0. On turn 1, JMP $1 sends A to cell 1. Each MOV copies itself one cell ahead and the process follows.

After four turns the cells look like this.

| Cell | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Code | JMP | MOV | MOV | MOV | MOV | DAT | DAT | DAT |
| Waiting | | | | | A | | | |

How many cells hold MOV? ______  How many processes are alive? ______

## 2. Share the turns

Reset the cells. Put SPL $2 at 0, MOV at 1 and DAT everywhere else for now. Turn 1 puts A at 1, then a new process B at 2. Write this queue as A1, B2. Work in pairs, one process each.

- Take the first process from the queue. Read what its cell holds **now**.
- MOV copies itself one cell ahead. Put the process at that new address at the back of the queue.
- DAT stops that process. Leave it out of the queue. Both processes use the same cells.

| Turn | Who runs? | Cell written | Queue afterwards, front first |
| --- | --- | --- | --- |
| 1 | A | none | A1, B2 |
| 2 | A | 2 | ______ |
| 3 | ___ | ___ | ______ |
| 4 | ___ | ___ | ______ |
| 5 | ___ | ___ | ______ |
| 6 | ___ | ___ | ______ |

Why does B survive turn 3? ___________________________________________

Reset again. Change only SPL $2 to SPL $3. B now starts at cell 3. What happens on turn 3? ________________________

Furthest MOV cell after turn 6 — JMP $1 ______   SPL $2 ______   SPL $3 ______

## 3. Save Clock

Reset for each launch. Clock is a second program at cell 8. It counts down from nine after each Imp turn. Get MOV to 8 by turn 9 and Clock runs it. Otherwise it moves to 9 and runs DAT next turn.

| Launch | Your prediction, copy or stop | What happened? |
| --- | --- | --- |
| JMP $1 | _____ | _____ |
| SPL $2 | _____ | _____ |
| SPL $3 | _____ | _____ |

**Exit question.** How can losing B help the team reach Clock sooner? Use two turns from your table as evidence.

____________________________________________________________________
