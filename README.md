# Core War for Mac · Source edition

This is a learning build with its own sandbox. The official icon, Store
submission files and production signing configuration are omitted. For a
fork choose your own bundle identifier, support contact and privacy notice.
Use the sandboxed Xcode target for a separate workspace.

The original software, project-authored examples and accompanying documentation
are available under the [MIT licence](LICENSE). Keep that notice with copies
and substantial portions. See [source credits](THIRD_PARTY_NOTICES.md) for
the separate historical references.

Two programs take turns in a ring of 8,000 memory cells. Imp copies its only instruction one cell ahead. Dwarf drops a stop instruction into every fourth cell. Which one survives?

Open **Help → Dwarf vs Imp — Five-Minute Lesson** to predict their first moves and replay the turn that decides the battle. Change a single digit and try again. The practice session leaves the main workspace alone.

[User guide](docs/help.md) · [Warrior credits](docs/help.md#warrior-credits) · [Source edition privacy](MacApp/Privacy.md)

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
