# Can one bit win four rounds?

**Core War computing course · Experiment 8 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Open the browser experiment](https://lcww1.github.io/core-war-support/bit.html), choose **Help → Can one bit win four rounds?** in the Mac course edition, or use paper and a pencil.

## 1. Try a fixed shot

Write 0 on one side of a scrap of paper and 1 on the other. The number facing up is your bit. Start every new match with 0 up.

One partner calls the moves in order. The other plays One Bit. In every round, Imp Ring writes MOV to cell 58 on turn 7 and reads that cell on turn 8. One Bit fires once, writing DAT. It wins if the shot lands **after the copy and before the read**. Otherwise the round is a tie.

A match lasts four rounds. Ring goes first on every turn of rounds 1 and 3. One Bit goes first in rounds 2 and 4. The core resets between rounds.

**Fixed** — Leave 0 up. Fire on turn 7 each round. Predict the number of wins ______

Record Win or Tie for One Bit. Round 1 ______  Round 2 ______  Round 3 ______  Round 4 ______

Who writes last on turn 7 in round 2? ____________________ What does Ring read? ______

## 2. Flip the bit

Start a fresh match with 0 up and a base turn of 7. The card stands for private memory called P-space.

- **In** is the number you see. Add it to the base turn to get the shot turn.
- **Out** is 1 minus In. Flip the card once per round, even after a tie. Use Out as the next In.

| Round | First to move | In | Shot turn | Out | Win or Tie |
| --- | --- | --- | --- | --- | --- |
| 1 | Ring | 0 | | | |
| 2 | One Bit | | | | |
| 3 | Ring | | | | |
| 4 | One Bit | | | | |

How many wins? ______ Why does the shot in round 2 need to move one turn later?

________________________________________________________________________

## 3. Test a different starting turn

Keep Flip and cell 58. Start with 0 up and a base turn of 8. Predict first, then check.

Shots ______  ______  ______  ______     Predicted wins ______     Actual wins ______

Why does the card keep flipping even if the shots miss? __________________________________

## 4. Find a rule that travels

Ring writes to 5 on turn 8 and to 32 on turn 9. It reads each cell one turn later. Use Flip. Which base gives four wins at each target?

Cell 5 ______     Cell 32 ______     My rule ____________________________________________

**Exit question** — Suppose Ring goes first in all four rounds. At 58 with base 7, which rule wins more often? Why?

________________________________________________________________________
