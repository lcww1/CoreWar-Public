# How does Seeker find Mice?

**Core War computing course · Experiment 3 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Try the browser experiment](https://lcww1.github.io/core-war-support/seeker.html), choose **Help → How does Seeker find Mice?** in the Mac course edition, or use just this sheet.

## 1. Follow the search

Mice is copying itself. If it survives to turn 73, it splits and starts a child process. Can Seeker stop it first? Take one program each. Every turn, Seeker acts first and Mice acts second.

- Load Mice at 31. Its 14 cells occupy 31 to 44. Start Seeker’s pointer at 12. Add 7 on turn 1 and check that address on turn 2. Add 7 again for each new address.
- Test B, the second number in a cell. If B is zero, skip the cell and check the next address two turns later. Otherwise flag it, write DAT there next turn, then jump, add and check. Each action takes one turn.

Fill in the four checks. The code and B-field show exactly what Seeker reads at each check.

| Turn | Cell | Code | B-field | Flag or skip? | Write turn, if any |
| --- | --- | --- | --- | --- | --- |
| ___ | ___ | DAT | 0 | ______ | ______ |
| ___ | ___ | DAT | 0 | ______ | ______ |
| ___ | ___ | DAT | 561 | ______ | ______ |
| ___ | ___ | JMP | 0 | ______ | ______ |

How many extra turns does a flag cost before the next check? ______

## 2. Move Mice one cell

At load 31, Mice uses the data at 33 on turn 2. It runs the jump at 40 on turns 7 and 12. All later checks after 40 read zero. Running DAT stops a process. A write alone leaves it running.

Will Mice stop or split? Why? ______________________________________________

Reset. Load Mice at 32. Seeker checks the same first four addresses. The third B-field is now 562. At 40 it reads SEQ with B = 792. Mice is due to run cell 40 on turn 11.

Turn of the write at 40 ______   What does Mice run? What happens? __________________

## 3. Does an earlier flag help?

Return Mice to 31. Stride 5 first flags data on turn 8, then flags cell 37 on turn 12. Mice is due to run cell 37 on turn 14. Compare this with your first run using stride 7.

Which stride flags first? ______   Which stops Mice first? On what turn? ______

**Exit question**   Can Seeker check a working instruction and still miss it? Use a cell as evidence.

__________________________________________________________________________
