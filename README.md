# Core War: Redcode Lab for Mac

**Can a program survive after a rival rewrites its code?** Two tiny programs take turns in a ring of 8,000 memory cells. Imp copies itself one cell ahead. Dwarf lays traps. Predict a move, rewind the three turns that decide the battle, then change one digit.

**[Try the five-minute browser lesson](https://lcww1.github.io/core-war-support/#lesson)** · [Computing course](#computing-course) · [Classroom materials](#teach-the-experiment) · [Build the Mac app](#build-and-test) · [User guide](docs/help.md)

[![Watch the 20-second Mac preview. Six replicators leave colourful bands across the memory grid, with process counts charted on the right.](https://lcww1.github.io/core-war-support/media/07-replicators.png)](https://lcww1.github.io/core-war-support/media/Core-War.mp4)

[Watch three battles in 20 seconds](https://lcww1.github.io/core-war-support/media/Core-War.mp4) · [Video description and player](https://lcww1.github.io/core-war-support/#preview) · [All nine screenshots](https://lcww1.github.io/core-war-support/#mac)

## Teach the experiment

- **In a browser** — [Dwarf vs Imp](https://lcww1.github.io/core-war-support/#lesson) walks through two recorded runs. Start with a prediction. The same starting cells and turn order make the effect of changing one digit visible.
- **On paper** — [Print the student sheet and teacher key](classroom/Dwarf-vs-Imp.pdf) or [adapt the editable text](classroom/Dwarf-vs-Imp.md). Hand out page one. Page two includes an optional puzzle about odd and even numbers.
- **On a Mac** — Choose **Help → Dwarf vs Imp — Five-Minute Lesson** or press **Shift-Command-I**. Click a cell or press **1**, **2** or **3**, then **Return** to continue. The practice window leaves your workspace alone.

| Predict Imp’s first write | Trace an instruction in the Nano core |
| --- | --- |
| [![Three numbered cell choices for Imp’s first move.](https://lcww1.github.io/core-war-support/media/06-your-turn.png)](https://lcww1.github.io/core-war-support/media/06-your-turn.png) | [![An 80-cell board shows Imp copying MOV from cell 30 to 31.](https://lcww1.github.io/core-war-support/media/03-nano.png)](https://lcww1.github.io/core-war-support/media/03-nano.png) |

## Computing course

### 1. Why does Dwarf miss?

**[Start the ten-minute experiment](https://lcww1.github.io/core-war-support/dwarf.html)** or choose **Help → Why does Dwarf miss?** in this source edition. Start on paper with a 20-cell ring. Find out why a stride of three reaches every cell, then follow a moving target. Move Imp one cell forward. Can the same code turn a tie into a win?

Try the twelve combinations of starting cell and stride in the last step. The browser calculates the two addresses at each drop. The Mac app runs each trial in a separate Standard battle. The tests check the actual writes around the near miss and compare the outcomes with pMARS.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with ring, trace and exit question | [One-page PDF](classroom/Dwarf-student.pdf) | [Markdown](classroom/Dwarf-student.md) |
| Teacher notes with timing, worked answers and extensions | [One-page PDF](classroom/Dwarf-teacher.pdf) | [Markdown](classroom/Dwarf-teacher.md) |

### 2. Can an Imp be everywhere at once?

**[Run the ten-minute queue experiment](https://lcww1.github.io/core-war-support/imp.html)** or choose **Help → Can an Imp be everywhere at once?** on the Mac. A trail of identical instructions can hide a single running process. Give Imp a second process, predict which one moves next and find out why both might be waiting for the same cell.

In the final challenge, race a countdown with three launch instructions and seven deadlines. Step back through the deciding turns. The Mac runs isolated 20-cycle battles. The browser models the two programs through the deciding turn. All 21 outcomes have been checked against pMARS.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a six-turn queue and a countdown challenge | [One-page PDF](classroom/Imp-student.pdf) | [Markdown](classroom/Imp-student.md) |
| Teacher notes with a worked trace and a one-tick extension | [One-page PDF](classroom/Imp-teacher.pdf) | [Markdown](classroom/Imp-teacher.md) |

### 3. How does Seeker find Mice?

**[Try the ten-minute search experiment](https://lcww1.github.io/core-war-support/seeker.html)** or choose **Help → How does Seeker find Mice?** on the Mac. Follow a scanner that tests one number in each cell. Move Mice one cell along and see how the same search can pass over a working jump in one battle and stop Mice in the next.

Try three strides and seven load addresses. Can you find a run where Seeker checks the very instruction that starts a child process and never raises a flag? The browser replays the Mac engine’s readings. All 21 results agree with pMARS at the 73-turn limit.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a search trace and a one-cell shift | [One-page PDF](classroom/Seeker-student.pdf) | [Markdown](classroom/Seeker-student.md) |
| Teacher notes with worked answers and a new search rule to test | [One-page PDF](classroom/Seeker-teacher.pdf) | [Markdown](classroom/Seeker-teacher.md) |

### 4. Why does Gemini drift?

**[Run the ten-minute debugging experiment](https://lcww1.github.io/core-war-support/gemini.html)** or choose **Help → Why does Gemini drift?** on the Mac. Trace the number inside a pointer as Gemini copies itself. A fixed jump works once, then lands one cell early. Can you repair the copy while keeping the same jump?

Compare three versions over two to eight hops. The Mac runs each battle from scratch. The browser models the copy loop and the tests compare all 462 displayed frames with the engine. All 21 outcomes agree with pMARS.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a pointer trace and a repair to test | [One-page PDF](classroom/Gemini-student.pdf) | [Markdown](classroom/Gemini-student.md) |
| Teacher notes with worked answers and a wraparound challenge | [One-page PDF](classroom/Gemini-teacher.pdf) | [Markdown](classroom/Gemini-teacher.md) |

### 5. How does Fang trap an Imp?

**[Run the ten-minute experiment](https://lcww1.github.io/core-war-support/fang.html)** or choose **Help → How does Fang trap an Imp?** on the Mac. At the start of turn 9, Imp is about to read a cell. Fang gets to write there first. Move Imp one cell either way, then use the process queue to explain what changed.

Try three strides and seven starting positions. All 21 trials end in a tie. Only three catch Imp with the second jump. The browser replay matches the Mac engine across all 294 turns. The pMARS debugger confirms the sequence of 588 instructions.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a two-player trace and a new trap to aim | [One-page PDF](classroom/Fang-student.pdf) | [Markdown](classroom/Fang-student.md) |
| Teacher notes with answers, process queues and a third jump to investigate | [One-page PDF](classroom/Fang-teacher.pdf) | [Markdown](classroom/Fang-teacher.md) |

### 6. How do three Imps form a ring?

**[Run the ten-minute experiment](https://lcww1.github.io/core-war-support/ring.html)** or choose **Help → How do three Imps form a ring?** on the Mac. A copy travels 27 cells while the process moves just one. Follow three processes around an 80-cell core. What happens if you give them one more cell?

Try seven core sizes and three spacings. The Mac runs the launcher and displays the live queue after each turn. The browser independently models all 255 turns. All 21 outcomes and 492 instruction fetches agree with pMARS. To include the debugger comparison in the test suite, set both PMARS to your interactive pMARS binary and PMARS_CDB to 1.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with an 80-cell ring and queue trace | [One-page PDF](classroom/Ring-student.pdf) | [Markdown](classroom/Ring-student.md) |
| Teacher notes with worked answers and an 8,000-cell challenge | [One-page PDF](classroom/Ring-teacher.pdf) | [Markdown](classroom/Ring-teacher.md) |

### 7. Can one hit stop all three Imps?

**[Run the ten-minute experiment](https://lcww1.github.io/core-war-support/hit.html)** or choose **Help → Can one hit stop all three Imps?** on the Mac. Fire a single shot at cell 58. In two trials the cell ends turn 8 holding DAT. Why do different numbers of Imps survive?

Watch both writes in order and follow the missing copies through the queue. Try three targets and seven firing turns. The browser independently models all 269 turns. All 21 outcomes and 535 instruction fetches agree with pMARS.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a timing table and queue trace | [One-page PDF](classroom/Hit-student.pdf) | [Markdown](classroom/Hit-student.md) |
| Teacher notes with worked answers and a reversed turn order | [One-page PDF](classroom/Hit-teacher.pdf) | [Markdown](classroom/Hit-teacher.md) |

### 8. Can one bit win four rounds?

**[Run the ten-minute experiment](https://lcww1.github.io/core-war-support/bit.html)** or choose **Help → Can one bit win four rounds?** on the Mac. The core resets between rounds and the first move changes hands. Can you time a single shot using only a card marked 0 on one side and 1 on the other?

Compare two versions of One Bit that differ by one digit in Redcode. The Mac uses the match engine and private P-space. The independent browser model agrees on all 120 rounds. The pMARS debugger confirmed 3,044 instruction fetches across 30 matches.

| Classroom resource | Print | Adapt |
| --- | --- | --- |
| Student worksheet with a two-sided card and match table | [One-page PDF](classroom/Bit-student.pdf) | [Markdown](classroom/Bit-student.md) |
| Teacher notes with worked answers and a change of schedule | [One-page PDF](classroom/Bit-teacher.pdf) | [Markdown](classroom/Bit-teacher.md) |

## Investigate a battle

Write a warrior in Redcode, run it against up to seven opponents and follow each write back to its source. Try [Imp](Examples/warriors/imp.red) and [Dwarf](Examples/warriors/dwarf.red) first. In free play, press **Command-G** to inspect a cell, **Option-Command-T** to focus the timeline and the arrow keys to step through history.

The app runs offline. The [keyboard and accessibility guide](docs/help.md#keyboard-and-accessibility) covers VoiceOver, motion, contrast and ways to distinguish warriors without colour.

[![Four bombers and two replicators leave diagonal tracks in the core.](https://lcww1.github.io/core-war-support/media/08-diagonals.png)](https://lcww1.github.io/core-war-support/media/08-diagonals.png)

## Build and test

Use macOS 14 or later and Xcode with Swift 6. Open **CoreWarMac.xcodeproj**, choose **CoreWarMac** and run on My Mac. The shared scheme builds the sandboxed app. When experimenting with a separate build, change its bundle identifier to keep workspaces separate. The checked-in Xcode project works without XcodeGen.

The package also provides a command-line simulator. From a terminal in this directory, run the following with Xcode selected.

```sh
swift test
swift run corewar fight --round-seed 42 Examples/warriors/dwarf.red Examples/warriors/imp.red
```

Expect Dwarf to win at cycle 2617. In a copy of dwarf.red, change the ADD instruction’s `#4` to `#5`. Keep the files in the same order and run with the same seed. The second run ties at 80,000 cycles.

Set `PMARS` to the absolute path of your own pMARS command-line binary to include the independent assembly and battle comparisons. The tests use temporary files. The app does not include or require pMARS.

## Explore the implementation

- [CoreWarKit](Sources/CoreWarKit) implements the assembler, loader, execution engine and match rules. See the [engine specification](docs/engine-spec.md) for compatibility limits.
- [CoreWarUI](Sources/CoreWarUI) contains the SwiftUI views, AppKit editor, recorder, teaching examples and workspace management.
- [CoreWarApp](Sources/CoreWarApp) contains the app entry point. The Xcode target adds sandbox entitlements and resources from [MacApp](MacApp).
- [CoreWarCLI](Sources/CoreWarCLI) supports reproducible battles and assembly from the terminal.

The SwiftPM development app uses a different storage location from the sandboxed Xcode app. Use **File → Import Earlier Setup** to copy a workspace and warriors. Keep the originals until you have checked the copies.

## Credits

A. K. Dewdney and David Jones developed Core War. This project supplies a Swift implementation and annotated examples for learning. See [sources and acknowledgements](THIRD_PARTY_NOTICES.md).

## About the source edition

This free, open-source edition has its own sandbox. It omits the official icon, Store submission files and production signing configuration. For a fork choose your own bundle identifier, support contact and privacy notice. Use the sandboxed Xcode target for a separate workspace.

The original software, project-authored examples and accompanying documentation are available under the [MIT licence](LICENSE). Keep that notice with copies and substantial portions. The screenshots and video above are hosted on the project website. See [source credits](THIRD_PARTY_NOTICES.md) for the separate historical references.

[Source edition privacy](MacApp/Privacy.md) · [Warrior credits](docs/help.md#warrior-credits) · [Mac app support](https://lcww1.github.io/core-war-support/support.html)
