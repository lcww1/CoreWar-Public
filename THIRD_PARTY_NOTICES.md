# Sources and acknowledgements

A. K. Dewdney and David Jones developed Core War. Dewdney introduced the game to readers of Scientific American in May 1984. This project implements a simulator in Swift and uses its own teaching examples. The source comments identify each edition separately from the origin of the idea. [Dewdney’s account](https://corewar.co.uk/dewdney/1984-05.htm)

## Redcode examples

| Material | Origin and implementation |
|---|---|
| Imp | The one-instruction copying operation from the [May 1984 column](https://corewar.co.uk/dewdney/1984-05.htm), expressed here with an explicit ICWS ’94 instruction modifier and our own teaching comments. |
| Dwarf | The [column’s bomber](https://corewar.co.uk/dewdney/1984-05.htm) advances by five. The guided experiment advances by four, starts its pointer at zero and copies a DAT. The comparison changes the stride to five. |
| Gemini | An exercise based on [Dewdney’s two-pointer copying strategy](https://corewar.co.uk/dewdney/1984-05.htm). This implementation uses a computed jump to handle a drifting copy distance. |
| Mice | The 14-cell teaching program illustrates replication. Chip Wendell’s [1986 tournament winner](https://corewar.co.uk/icwt1986.htm) inspired the design. The original tournament listing is available [separately](https://corewar.co.uk/icwt1986/mice.red). |
| Imp Ring | A three-process launcher written for this app. The [1994 Core War Newsletter](https://corewar.co.uk/tcwn/tcwn18.htm) credits Anders Ivner with the 1992 imp ring technique. |
| Fang and Seeker | Examples written for this app to illustrate jump traps and B-field scanning. |
| Three Marks | A five-cell exercise written for this Field Guide. It shows how changing dialect changes CMP. The historical dialect discussion refers to A. K. Dewdney’s *The Armchair Universe* and the 1984–85 columns. |

## Reference software and material

The [pMARS simulator](http://www.koth.org/pmars/) by Albert Ma, Nándor Sieben, Stefan Strack and Mintardjo Wangsawidjaja is an optional test reference. The source headers of versions 0.9.4 and 0.9.5 specify GNU GPL version 2 or later. The tests can run a separately supplied executable. This project distributes neither pMARS nor its sample files.

The source edition covers the project's own contributions. No rights in third-party publications, historical listings, external software or names are conveyed by these credits. The official app icon and its derivatives are excluded from the source edition. Liam Welsh created the icon through iterative image generation with Google Gemini.
