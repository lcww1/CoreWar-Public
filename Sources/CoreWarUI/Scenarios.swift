/// First-run scenario per ui-spec §14: the app opens *into* Core War —
/// Dwarf vs Imp, loaded and paused at cycle 0.

public enum Scenarios {
    public static let dwarfSource = """
    ;redcode-94
    ;name Dwarf
    \(Library.dwarfCredit)
    ;strategy Bombs every 4th cell with DAT while sitting safely between the hits.

            ORG start
    start   ADD.AB  #4, $3          ; advance the bomb pointer (b-field of the DAT)
            MOV.I   $2, @2          ; drop a copy of the DAT where the pointer aims
            JMP     $-2             ; loop forever
            DAT     #0, #0          ; the bomb (and the pointer, in its b-field)
            END
    """

    public static let impSource = """
    ;redcode-94
    ;name Imp
    \(Library.impCredit)
    ;strategy Copies itself one cell ahead, forever. Can Dwarf's bombs catch it?

            ORG imp
    imp     MOV.I   $0, $1          ; copy this whole cell into the next one
            END
    """

    public static let firstRunSeed: UInt64 = 42
}
