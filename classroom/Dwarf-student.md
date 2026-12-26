# Why does Dwarf miss?

**Core War computing course · Experiment 1 · Student worksheet · 10 minutes**

Name ____________________________    Partner ____________________________

[Try the browser experiment](https://lcww1.github.io/core-war-support/dwarf.html), choose **Help → Why does Dwarf miss?** in the course edition for Mac, or use just this page.

## 1. Leave a trail

Draw a ring numbered 0 to 19. Start at 0. Add four each time, wrapping back to 0 after 19. Mark each cell you visit. Stop at the first repeat. Count 0 only once.

- Write the trail, including the first repeat. ____________________________
- How many different cells did you mark? ______
- Try strides of five and three. How many different marks do you get with each? ______ and ______
- Which stride reaches every cell? What does it have in common with 20? ____________________________

## 2. Chase a moving program

In a ring of 8,000 cells, Dwarf acts first in each cycle. It drops a stop instruction (DAT) every three cycles. Imp copies itself one cell ahead each cycle. It overwrites old traps. Dwarf must hit the cell Imp is about to run on that very turn.

Take one program each. Between drops, Dwarf’s target advances five cells and Imp advances three. How much does the gap shrink per drop? ______

Number drops from zero. Imp starts at 4291. Find each gap by subtracting Dwarf’s address from Imp’s. Fill in the missing numbers.

| Drop | Dwarf writes | Imp will run | Gap |
| --- | --- | --- | --- |
| 0 | 3421 | 4292 | 871 |
| 1 | ____ | ____ | ____ |
| 435 | 5596 | 5597 | ____ |
| 436 | ____ | ____ | ____ |

Does Dwarf hit Imp? Explain why another lap of 8,000 cells will or will not help.

____________________________________________________________________

## 3. Move Imp one cell

Keep stride five. Start Imp at 4292. At drop 0, Imp will run 4293. Dwarf still writes to 3421.

- New gap ______   Further drops to close it ______   Meeting cell ______
- What changed about the gap? __________________________________________

**Exit question.** Predict the result for Imp starting at 4294. Give a reason before you test it.

____________________________________________________________________
