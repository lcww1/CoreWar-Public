# How does Seeker find Mice?

**Core War computing course · Experiment 3 · Teacher notes · 10 minutes**

[Run the browser experiment](https://lcww1.github.io/core-war-support/seeker.html) or choose **Help → How does Seeker find Mice?** in the Mac course edition.

**Aim**   Explain what a one-number test can miss. Distinguish reading a cell, changing it and running the new instruction. Compare time to first flag with time to stop Mice.

**Set up**   One [worksheet](Seeker-student.md) per pair. Let Seeker call out each check and write. Have Mice say when it uses the cell. Paper alone is enough. The Mac and browser offer 21 trials.

## 0–4 minutes · Follow the search

Seeker adds before checking, so it starts by checking 19. It tests only the B-field. A flag costs two extra turns. After turn 6, count out write on 7, jump on 8, add on 9 and check on 10.

| Turn | Cell | Code | B-field | Flag or skip? | Write turn, if any |
| --- | --- | --- | --- | --- | --- |
| 2 | 19 | DAT | 0 | skip | none |
| 4 | 26 | DAT | 0 | skip | none |
| 6 | 33 | DAT | 561 | flag | 7 |
| 10 | 40 | JMP | 0 | skip | none |

Ask why 561 counts. In the 800-cell core, a distance of 1361 wraps to 561. That is data. Mice read it on turn 2, before Seeker replaced it on turn 7.

## 4–7 minutes · Move Mice one cell

**Load 31**   Mice runs JMP at 40 on turns 7 and 12. Seeker skips it on turn 10 because B is zero. No later check triggers a write. Mice splits on turn 73 and queues a child at 596.

**Load 32**   The third check still flags data. At 40, SEQ has B = 792, the stored value of −8. Seeker flags it on turn 10 and writes DAT on 11. Mice runs that DAT later on turn 11 and stops.

## 7–10 minutes · Does an earlier flag help?

Back at 31, stride 7 flags first on turn 6. Stride 5 first flags on turn 8. The flag at 37 on turn 12 leads to a write on 13. Mice runs DAT and stops on 14. The slower search stops Mice first.

**Exit answer**   Yes. At load 31, the jump at 40 uses its first number. The zero in its second field makes it invisible to this test even while Mice uses it.

## Extensions

- Try stride 11 and load 34. Seeker checks SPL at 45 on turn 6. B is zero. All 36 checks skip and Mice splits on turn 73.
- Change the rule on paper. Flag every instruction except DAT. With stride 7 and load 31, Seeker skips 33 and reaches 40 on turn 8. It flags JMP and writes on 9. Mice runs DAT on 12.

Tiny rules, 800 cells. Turn 1 is cycle 0. Both programs alive on turn 73 means a tie at the classroom limit. A longer battle could end differently. All 21 outcomes agree with pMARS.
