# Why does Gemini drift?

**Core War computing course · Experiment 4 · Teacher notes · 10 minutes**

[Run the browser experiment](https://lcww1.github.io/core-war-support/gemini.html) or choose **Help → Why does Gemini drift?** in the Mac course edition.

**Aim**   Trace a changing pointer. Explain how copying a number at a particular moment can move a program by one extra cell. Design a test that catches the error.

**Set up**   Give each pair one [worksheet](Gemini-student.md). One pupil updates the pointers and the other copies the current values. Use the paper alone, or replay the key turns in the app or browser.

## 0–2 minutes · Find the first copy

A pointer holds a distance from its own address. The pointer at 1 holds 99, so the first write lands at 100. The copy fills 100 to 108. Its first two cells hold DAT. MOV is the third cell, at 102.

## 2–5 minutes · Catch the change

Cell 0 still holds zero when Gemini copies it into 100 on turn 1. By turn 3 both pointers have increased. The destination pointer at 1 now holds 100. On turn 6 the copy at 101 inherits that 100.

Ask which two numbers to add. The pointer lives at 101 and holds 100, so the next copy begins at 201. The gap has grown from 100 to 101. The new MOV will be at 203.

## 5–9 minutes · Test the second jump

| Rule | Copy 2 begins | MOV cell | Jump lands | MOV or DAT? |
| --- | --- | --- | --- | --- |
| Follow | 201 | 203 | 203 | MOV |
| Fixed | 201 | 203 | 202 | DAT |
| Reset | 200 | 202 | 202 | MOV |

- **Follow**   After nine writes the old pointer aims just past the copy. Subtracting seven points it back to MOV. The jump follows it to 203 on turn 92.
- **Fixed**   The second jump goes from entry 102 to 202. Gemini runs DAT there on turn 93 and stops. The first jump alone would miss this bug.
- **Reset**   On turn 45 Gemini restores 99 at 101. Now 101 + 99 = 200. This puts MOV at 202, exactly where the fixed jump lands. Repeat the repair on each hop.

## Last minute · Exit answer

Both Fixed and Reset land at 202 on the second jump. Without the repair, 202 holds the copy’s second DAT. With the repair, the copy begins one cell earlier and 202 holds MOV.

**Extension**   Try hop 8 in a ring of 800 cells. Follow adds 100 through 107 to the initial entry 2. The extra distances sum to 28, so it wraps to 30. Reset advances 800 cells and returns to 2. Fixed already stopped on hop 2.

A hop takes 46 turns. Turn 1 is engine cycle 0. A second program jumps in place at 760. The trial ends when Gemini stops or runs the first instruction after the selected jump. All 21 outcomes agree with pMARS.
