# Can one bit win four rounds?

**Core War computing course · Experiment 8 · Teacher notes · 10 minutes**

[Open the browser experiment](https://lcww1.github.io/core-war-support/bit.html) or choose **Help → Can one bit win four rounds?** in the Mac course edition. For paper only, give each pair the [worksheet](Bit-student.md), a pencil and a scrap of paper marked 0 on one side and 1 on the other.

**Learning goal** — Trace one bit of persistent state across a reset. Explain why an alternating strategy works on a predictable schedule and what would make it fail.

## 0–2 min · Keep the shot fixed

Separate a turn from a round. Both warriors normally act once per turn. The starter stays first throughout a round and changes for the next. Ring copies MOV to 58 on turn 7 and reads 58 on turn 8. One Bit wins by writing DAT between those events.

With the shot fixed on turn 7, the results are **Win, Tie, Win, Tie**. In round 2 One Bit acts first. Ring writes MOV last on turn 7, so it reads MOV on turn 8. Ask partners to call both writes aloud before counting the two wins.

## 2–5 min · Follow the memory

Start from 0 for a new match. For each round, add In to the base turn of 7, then save 1 minus In as Out. Point from each Out to the next In. Keep the card when the core resets.

| Round | First to move | In | Shot turn | Out | Result |
| --- | --- | --- | --- | --- | --- |
| 1 | Ring | 0 | 7 | 1 | Win |
| 2 | One Bit | 1 | 8 | 0 | Win |
| 3 | Ring | 0 | 7 | 1 | Win |
| 4 | One Bit | 1 | 8 | 0 | Win |

The turn 8 shot in round 2 follows the turn 7 copy and lands just before Ring reads. All four rounds are wins. The shot uses In even though the program saves Out before firing.

## 5–8 min · Does the warrior learn?

At base 8 the shots are **8, 9, 8, 9**. All four arrive after the read. There are zero wins. Flip keeps alternating because the previous result never enters its calculation.

The core reloads each round. One Bit reads private P-space slot 1 with LDP and writes it with STP. Slot 0 holds the previous result. One Bit ignores it. In a fresh match, changing the save line from **STP.AB #0, #1** to **STP.AB #1, #1** switches Fixed to Flip. The preceding SUB subtracts In from that first number.

## 8–10 min · Change the schedule

**Transfer** — Set the base to the turn when Ring writes. Cell 5 needs base 8 and shots 8, 9, 8, 9. Cell 32 needs base 9 and shots 9, 10, 9, 10. Across the 30 matches, three score four wins, six score two and 21 score zero.

**Exit answer** — If Ring always goes first, Fixed at 7 wins four times. Flip wins only rounds 1 and 3. Look for an explanation that links the stored bit to the regular change of starter. A bit can track two alternating states, but it cannot predict an arbitrary schedule.
