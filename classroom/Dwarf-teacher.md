# Why does Dwarf miss?

**Core War computing course · Experiment 1 · Teacher notes · 10 minutes**

**Aim** — Explain how a shared factor limits a repeating pattern and use the change in a gap to predict a meeting. Pupils need subtraction and the idea of odd and even numbers. Introduce greatest common divisors (GCDs) after they see the pattern.

**Set up** — Print one student sheet per pair. Use the [browser experiment](https://lcww1.github.io/core-war-support/dwarf.html), **Help → Why does Dwarf miss?** in the Mac course edition, or paper alone. One pupil tracks Dwarf, the other Imp. Ask for a prediction before selecting **Closest pass**.

## 0–3 minutes · Leave a trail

Trace 0 → 4 → 8 → 12 → 16 → 0. Count five different cells. With stride five there are four. With stride three there are 20. Three and 20 have no common factor greater than one.

The first repeat comes when the distance travelled is a multiple of 20. Divide the ring size by its greatest common divisor with the stride. For stride four, 20 ÷ GCD(20, 4) = 5. The ring represents one pointer moving freely.

## 3–7 minutes · Chase a moving program

Dwarf acts first. It runs ADD, MOV, JMP. Only MOV drops DAT. Imp copies itself ahead each cycle. At drop zero, Dwarf has added five to its pointer at 3416 and Imp has already advanced from 4291 to 4292. The gap then shrinks by 5 − 3 = 2 per drop.

| Drop | Dwarf writes | Imp will run | Gap |
| --- | --- | --- | --- |
| 0 | 3421 | 4292 | 871 |
| 1 | 3426 | 4295 | 869 |
| 435 | 5596 | 5597 | +1 |
| 436 | 5601 | 5600 | −1 |

**Misconception** — “Dwarf is faster, so it must catch Imp.” Ask pupils to point to the missing zero. Subtracting two and adding 8,000 both preserve oddness. Imp overwrites old traps and later rewrites Dwarf. Both survive to the 80,000-cycle limit.

## 7–10 minutes · Move Imp one cell

Starting Imp at 4292 gives a gap of 4293 − 3421 = 872. It takes 436 more drops. Dwarf writes DAT at 3421 + 5 × 436 = 5601 in cycle 1 + 3 × 436 = 1309. Imp runs it and stops. Only the start changed. The gap is now even.

**Exit answer** — At 4294 the gap is 874. Dwarf wins at drop 437, cell 5606, cycle 1312. Look for a justification using the even gap, beyond a correct guess.

## Take it further

- What does stride six reach on the 20-cell ring? Ten cells, since GCD(20, 6) = 2.
- For a moving target use the relative step. A possible meeting requires GCD(8000, stride − 3) to divide the first gap. With stride four and Imp at 4291, the gap is 872 and closes by one. Dwarf wins at cell 6908 in cycle 2617.
- The rule assumes both loops keep running unchanged. A warrior could be overwritten first. The 12 practice outcomes have been checked against the Mac engine and pMARS.
