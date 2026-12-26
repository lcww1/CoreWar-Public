# Why does Gemini drift?

**Core War computing course · Experiment 4 · Student worksheet · 10 minutes**

Name _________________________   Partner _________________________

[Try the browser experiment](https://lcww1.github.io/core-war-support/gemini.html), choose **Help → Why does Gemini drift?** in the Mac course edition, or use just this sheet.

## 1. Find the first copy

Gemini copies its nine cells, then jumps into the copy. Each version begins with two data cells (DAT), then the first instruction to run (MOV). Here are the first three cells of the original.

| 0 · Source pointer | 1 · Destination pointer | 2 · Entry |
| --- | --- | --- |
| DAT, B = 0 | DAT, B = 99 | MOV |

Add the destination pointer’s cell number to its value B. The sum tells MOV where to put a copy of cell 0. Gemini copies the remaining cells in order.

First copy begins at 1 + 99 = ______   First copy’s MOV is at ______

## 2. Catch the change

One partner updates the pointers. The other copies the numbers. Work in turn order. After a number changes, use its new value.

- **Turn 1**   Copy cell 0. What value of B goes into the copy? ______
- **Turn 3**   Both pointers have increased by one. What is B in cell 1 now? ______
- **Turn 6**   Copy cell 1 into cell 101. What value of B does cell 101 inherit? ______
- **Next hop**   Where will the second copy begin? 101 + ______ = ______

## 3. Test the second jump

All three rules reach MOV at 102 on the first jump. For the next jump, **Follow** goes to the new MOV. **Fixed** jumps 100 from 102. **Reset** first restores 99 in cell 101 before the second copy begins, then uses the same fixed jump. Running DAT stops Gemini.

| Rule | Copy 2 begins | MOV cell | Jump lands | MOV or DAT? |
| --- | --- | --- | --- | --- |
| Follow | ______ | ______ | ______ | ______ |
| Fixed | ______ | ______ | ______ | ______ |
| Reset | ______ | ______ | ______ | ______ |

Which rule stops on the second jump? ________________________

**Exit question**   Why can two rules land at 202 with different results? Use the table as evidence.

__________________________________________________________________________

__________________________________________________________________________
