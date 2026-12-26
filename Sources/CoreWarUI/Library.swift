/// The curriculum library per ui-spec §9: ordered as a progression, each
/// entry annotated in its own source (the comments ARE the tutorial), with a
/// "what to watch" note and a suggested opponent. Every entry is verified by
/// tests in our engine — behavior claims here are tested claims.

import CoreWarKit
import CryptoKit
import Foundation

public struct LibraryEntry: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let archetype: String
    public let whatToWatch: String
    public let suggestedOpponentID: String?
    public let source: String
    /// Core-size constraint note, if any (also enforced via ;assert).
    public let requires: String?
}

public struct Scenario: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let blurb: String
    public let warriorIDs: [String]
    public let seed: UInt64
}

public enum Library {
    // The byline identifies the edition supplied here. An origin comment
    // credits the historical design without attributing this code to its inventor.
    private static func credit(_ origin: String) -> String {
        ";author Core War project\n;origin \(origin)"
    }

    static let impCredit = credit("ICWS '94 adaptation of Imp from A. K. Dewdney's May 1984 column.")
    static let dwarfCredit = credit("Based on Dwarf in A. K. Dewdney's May 1984 column. This version steps by four.")

    // One exercise in both dialects. Changing just the header is a deliberate
    // counterexample: CMP skips on the opposite condition under ICWS '94.
    public static let threeMarksSource = """
    ;redcode-84
    ;name Three Marks
    \(credit("Field Guide exercise written for this app to demonstrate CMP."))
    MOV #37, @3
    ADD #8, 2
    CMP 1, #33
    DAT 9
    JMP -4
    """

    static let threeMarksTranslation = """
    MOV.AB #37, @3
    ADD.AB #8, $2
    SNE.B  $1, #33
    DAT.F  #0, $9
    JMP.B  $-4
    """

    // A restored workspace can hold the exact unedited text from the previous
    // edition. Recognise those buffers without rewriting anyone's source.
    private static let builtIns: Set<String> = {
        let sources = [Scenarios.impSource, Scenarios.dwarfSource, threeMarksSource] + entries.map(\.source)
        let priorAuthors = [
            "Imp": "A. K. Dewdney", "Dwarf": "A. K. Dewdney",
            "Gemini": "A. K. Dewdney (adapted)",
            "Mice": "after Chip Wendell (1986 champion; reconstruction in its spirit)",
            "Seeker": "CoreWar curriculum", "Fang": "CoreWar curriculum (a minimal vampire)",
            "Imp Ring": "CoreWar curriculum"
        ]
        var known = Set(sources)
        for source in sources {
            let meta = Assembler.scanMetadata(source)
            guard let name = meta.name, let origin = meta.origin, let author = priorAuthors[name] else { continue }
            let prior = source.replacingOccurrences(of: credit(origin), with: ";author \(author)")
            known.insert(prior)
            // These comments also changed between teaching editions.
            switch name {
            case "Imp":
                known.insert(prior.replacingOccurrences(
                    of: "A process executing my copy starts copying me too.",
                    with: "I never kill anyone — I overwrite them into being me."))
            case "Gemini":
                known.insert(prior.replacingOccurrences(
                    of: "Two pointers move the program one instruction at a time.",
                    with: "The first mobile warrior — ancestor of every replicator."))
            case "Seeker":
                for edition in [source, prior] {
                    known.insert(edition.replacingOccurrences(
                        of: ";strategy Scan every STEPth cell. A nonzero B-field triggers a\n;strategy write, even on data or my own code. I skip instructions\n;strategy with B equal to zero.",
                        with: ";strategy Scan every STEPth cell; anything with a non-zero b-field\n;strategy is alive, so bomb it. Faster coverage than blind bombing —\n;strategy but the scan can find my own code too. Real scanners\n;strategy add self-avoidance; feel free to try.")
                        .replacingOccurrences(of: "; B zero? keep scanning",
                                              with: "; empty (b-field zero)? keep scanning"))
                }
            case "Fang":
                known.insert(prior.replacingOccurrences(
                    of: "at my pit. SPL keeps a child in the pit while the parent\n;strategy continues into my bombing loop.",
                    with: "at my pit. Enemy processes that execute a fang jump into\n;strategy the pit and spin forever: captured, not killed.")
                    .replacingOccurrences(of: "child stays here, parent enters loop",
                                          with: "the trap: processes multiply in place, harmless"))
            default: break
            }
        }
        return known
    }()

    // Keep unedited workspaces clean without bundling the retired book listing.
    // UTF-8 byte count → SHA-256 of the exact buffer, before and after credits
    // were added. Any student edit must still trigger draft recovery.
    private static let retiredGuideExamples = [
        45: "7054ee44065c434e0e43dfd22c9634e5d092a0a5b2abaefce43371cde3debff7",
        184: "4fc6cd016f59d15397d42a6711f93deb262b0bacb49ee0192794848749fabf99"
    ]

    static func isBuiltIn(_ source: String) -> Bool {
        if builtIns.contains(source) { return true }
        guard source.hasPrefix(";redcode-84\n"),
              let expected = retiredGuideExamples[source.utf8.count] else { return false }
        let digest = SHA256.hash(data: Data(source.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() == expected
    }

    public static func entry(_ id: String) -> LibraryEntry? {
        entries.first { $0.id == id }
    }

    public static let entries: [LibraryEntry] = [
        LibraryEntry(
            id: "imp",
            name: "Imp",
            archetype: "The atom",
            whatToWatch: "Follow the copy one cell ahead of Imp. What happens if another warrior executes that copy?",
            suggestedOpponentID: "dwarf",
            source: """
            ;redcode-94
            ;name Imp
            \(impCredit)
            ;strategy The smallest living warrior: copy myself one cell
            ;strategy ahead, then execution arrives there and does it again.
            ;strategy A process executing my copy starts copying me too.

                    ORG imp
            imp     MOV.I   $0, $1          ; copy this whole cell to the next
                    END
            """,
            requires: nil),

        LibraryEntry(
            id: "dwarf",
            name: "Dwarf",
            archetype: "The bomber",
            whatToWatch: "DAT bombs marching around the core every 4th cell, while Dwarf sits safely in the gap of its own pattern. Bombing is blind — it never looks, it just tiles.",
            suggestedOpponentID: "imp",
            source: """
            ;redcode-94
            ;name Dwarf
            \(dwarfCredit)
            ;strategy Blind bombing: throw a DAT at every 4th cell, forever.
            ;strategy My own code sits at addresses the pattern never hits.
            ;assert CORESIZE % 4 == 0

                    ORG start
            start   ADD.AB  #4, $3          ; advance the bomb pointer (the DAT's b-field)
                    MOV.I   $2, @2          ; drop a copy of the DAT where it points
                    JMP     $-2             ; loop forever
                    DAT     #0, #0          ; the bomb — and, in its b-field, the pointer
                    END
            """,
            requires: "core size divisible by 4"),

        LibraryEntry(
            id: "gemini",
            name: "Gemini",
            archetype: "The traveler",
            whatToWatch: "It copies all nine of its cells ~100 ahead, then leaps into the copy. Watch the gap stretch by one cell per generation — a real off-by-one in the copy loop. The leap survives it only because it's computed through the dst pointer; a fixed-offset jump dies on hop two. Try 'fixing' the leap to a constant and ask the post-mortem what happened.",
            suggestedOpponentID: "dwarf",
            source: """
            ;redcode-94
            ;name Gemini
            \(credit("Adapted from Gemini in A. K. Dewdney's May 1984 column, with a computed jump."))
            ;strategy Copy myself GAP cells ahead, then continue from the copy.
            ;strategy Two pointers move the program one instruction at a time.
            ;strategy The final leap is computed via dst, so it stays correct
            ;strategy even though the gap drifts +1 per generation.
            GAP     EQU     100
                    ORG     start
            src     DAT     #0, #0          ; b: which of my cells to copy next
            dst     DAT     #0, #GAP-1      ; b: where it lands (relative to this cell)
            start   MOV.I   @src, @dst      ; copy one of my cells, GAP ahead
                    ADD.AB  #1, $src
                    ADD.AB  #1, $dst
                    SEQ.AB  #9, $src        ; copied all 9 of me?
                    JMP     $start          ; not yet — keep copying
                    SUB.AB  #7, $dst        ; aim dst.b at the copy's entry
                    JMP     @dst            ; leap — computed, so drift can't kill it
                    END
            """,
            requires: nil),

        LibraryEntry(
            id: "mice",
            name: "Mice",
            archetype: "The plague",
            whatToWatch: "The process counter in the sidebar. One process becomes two, four, a horde — each SPL putting a child to work in a fresh copy. You can't kill what you can't catch all of.",
            suggestedOpponentID: "dwarf",
            source: """
            ;redcode-94
            ;name Mice
            \(credit("Teaching reconstruction inspired by Chip Wendell's Mice, winner of the 1986 tournament."))
            ;strategy Replicator: copy myself STEP ahead, SPL a child into the
            ;strategy copy, shift the target, repeat. Population is armor.
            STEP    EQU     1361
                    ORG     top
            src     DAT     #0, #0
            dst     DAT     #0, #0
            hop     DAT     #0, #STEP
            top     MOV.AB  #0, $src        ; reset: copy from my cell 0
                    MOV.B   $hop, $dst      ; reset: land the copy hop.b ahead
            loop    MOV.I   @src, @dst      ; copy one cell
                    ADD.AB  #1, $src
                    ADD.AB  #1, $dst
                    SEQ.AB  #14, $src       ; all 14 cells copied?
                    JMP     $loop
                    SUB.AB  #11, $dst       ; point dst.b at the copy's `top`
                    SPL     @dst, $0        ; child starts working in the copy
                    ADD.AB  #STEP, $hop     ; my next copy lands further out
                    JMP     $top
                    END
            """,
            requires: nil),

        LibraryEntry(
            id: "seeker",
            name: "Seeker",
            archetype: "The hunter",
            whatToWatch: "Follow each read. Seeker tests just the B-field. Which instructions does it pass over? Watch what happens when a scan reaches Seeker’s own code.",
            suggestedOpponentID: "mice",
            source: """
            ;redcode-94
            ;name Seeker
            \(credit("Scanner example written for this app. It tests the B-field before bombing."))
            ;strategy Scan every STEPth cell. A nonzero B-field triggers a
            ;strategy write, even on data or my own code. I skip instructions
            ;strategy with B equal to zero.
            STEP    EQU     7
                    ORG     scan
            ptr     DAT     #0, #12         ; scan pointer (starts past my code)
            scan    ADD.AB  #STEP, $ptr     ; stride forward
                    JMZ.B   $scan, @ptr     ; B zero? keep scanning
                    MOV.I   $bomb, @ptr     ; found something — bomb it
                    JMP     $scan
            bomb    DAT     #0, #0
                    END
            """,
            requires: nil),

        LibraryEntry(
            id: "fang",
            name: "Fang",
            archetype: "The trapper",
            whatToWatch: "A JMP trap sends an enemy process to the pit. SPL leaves a child there while the parent runs Fang’s own code. Watch the process count grow.",
            suggestedOpponentID: "imp",
            source: """
            ;redcode-94
            ;name Fang
            \(credit("Vampire example written for this app. Its jump traps lead to a process pit."))
            ;strategy Scatter JMP traps ("fangs") around the core, each aimed
            ;strategy at my pit. SPL keeps a child in the pit while the parent
            ;strategy continues into my bombing loop.
            STEP    EQU     11
                    ORG     loop
            ptr     DAT     #0, #7          ; where the next fang lands
            pit     SPL     $0, #0          ; child stays here, parent enters loop
            loop    ADD.AB  #STEP, $ptr
                    MOV.A   #pit-ptr, $fang ; reset the fang's JMP offset (a-field!)...
                    SUB.BA  $ptr, $fang     ; ...minus ptr.b = pit relative to the fang's cell
                    MOV.I   $fang, @ptr     ; throw the fang
                    JMP     $loop
            fang    JMP     $0, #0          ; template; a-field set before each throw
                    END
            """,
            requires: nil),

        LibraryEntry(
            id: "impring",
            name: "Imp Ring",
            archetype: "The hydra",
            whatToWatch: "Three heads spaced S = (CORESIZE+1)/3 apart, each writing S ahead. The magic: 3·S ≡ 1 (mod CORESIZE), so by the time a head returns to run, the previous head has paved its next cell. The catch: that paving arrives barely one cell ahead of the head that needs it — break any single link (a bomb, a fang, a conversion) and all three heads starve on unpaved core within a few cycles. Watch for it: three healthy-looking trails dying near-simultaneously on \"untouched core\" is the ring's signature collapse.",
            suggestedOpponentID: "dwarf",
            source: """
            ;redcode-94
            ;name Imp Ring
            \(credit("Three-point launcher for this app, based on Anders Ivner's 1992 imp ring."))
            ;strategy Three processes spaced S apart, each running MOV.I $0, $S.
            ;strategy S is the 3-point "imp number": 3·S = CORESIZE+1, so every
            ;strategy head's next cell is paved by the head behind it, forever.
            ;assert (CORESIZE+1) % 3 == 0
            S       EQU     (CORESIZE+1)/3
                    ORG     start
            start   MOV.I   $imp, $imp-(S+1) ; plant a head one spacing behind...
                    MOV.I   $imp, $imp+(S-1) ; ...and one ahead (offsets absorb launch skew)
                    SPL     $imp-(S+1), $0
                    SPL     $imp+(S-1), $0
                    JMP     $imp            ; the launcher itself becomes head one
            imp     MOV.I   $0, $S          ; the ring imp: write one spacing ahead
                    END
            """,
            requires: "CORESIZE+1 divisible by 3 (true for 80, 800, 8000)"),
    ]

    // MARK: - Scenarios (ui-spec §9: one click = full setup, loaded, paused)

    public static let scenarios: [Scenario] = [
        Scenario(
            id: "first-blood",
            title: "First blood",
            blurb: "The original matchup: can Dwarf's blind bombs catch the marching Imp — or does the Imp convert Dwarf into a second imp?",
            warriorIDs: ["dwarf", "imp"], seed: 42),
        Scenario(
            id: "plague-vs-bombs",
            title: "The plague",
            blurb: "Mice multiplies faster than Dwarf can bomb. Watch the process sparkline — this fight is decided by population.",
            warriorIDs: ["mice", "dwarf"], seed: 7),
        Scenario(
            id: "hunter-hunted",
            title: "Hunter & hunted",
            blurb: "Seeker's sweep against Mice's spread. Can the scanner find the copies faster than they breed?",
            warriorIDs: ["seeker", "mice"], seed: 3),
        Scenario(
            id: "the-trap",
            title: "The trap",
            blurb: "Watch Imp jump into Fang’s pit and execute SPL at cycle 2,554. What happens to its process count?",
            warriorIDs: ["fang", "imp"], seed: 37),
        Scenario(
            id: "hydra",
            title: "The hydra",
            blurb: "Three imp heads against one bomber. Which head writes the next cell for each of its neighbours? A single missing write can break the ring.",
            warriorIDs: ["dwarf", "impring"], seed: 5),
    ]

    // MARK: - Templates (ui-spec §9: knobs teach; output is honest Redcode)

    /// The ⌘N skeleton: one harmless instruction that assembles under every
    /// preset (including Nano's 5-cell limit), with the metadata conventions
    /// spelled out so a fresh warrior teaches them by example.
    public static func newWarriorTemplate(author: String?) -> String {
        var lines = [
            ";redcode-94",
            ";name Untitled",
        ]
        if let author {
            lines.append(";author \(author)")
        }
        lines.append(contentsOf: [
            ";strategy What's the plan? These comments travel with the file.",
            "",
            "        ORG start",
            "start   JMP $start          ; spin in place — replace me",
            "        END",
        ])
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parameterized bomber (Dwarf's archetype with adjustable stride/payload).
    public static func bomberTemplate(step: Int, splBombs: Bool) -> String {
        let bomb = splBombs
            ? "SPL     $0, #0          ; stun bomb: victims fork here forever"
            : "DAT     #0, #0          ; kill bomb"
        return """
        ;redcode-94
        ;name Bomber s\(step)
        \(credit("Bomber template based on Dwarf from A. K. Dewdney's May 1984 column."))
        ;strategy Blind bomber with stride \(step). Strides sharing a factor
        ;strategy with CORESIZE tile only part of the core; coprime strides
        ;strategy cover everything. Change STEP and watch the pattern.
        STEP    EQU     \(step)
                ORG     start
        start   ADD.AB  #STEP, $3
                MOV.I   $2, @2
                JMP     $-2
        \(bomb)
                END
        """
    }

    /// Parameterized scanner.
    public static func scannerTemplate(stride: Int) -> String {
        """
        ;redcode-94
        ;name Scanner s\(stride)
        \(credit("Scanner template based on this app's Seeker."))
        ;strategy Scan every \(stride)th cell for a non-zero b-field; bomb hits.
        STEP    EQU     \(stride)
                ORG     scan
        ptr     DAT     #0, #12
        scan    ADD.AB  #STEP, $ptr
                JMZ.B   $scan, @ptr
                MOV.I   $bomb, @ptr
                JMP     $scan
        bomb    DAT     #0, #0
                END
        """
    }

    /// Parameterized replicator.
    public static func replicatorTemplate(hop: Int) -> String {
        """
        ;redcode-94
        ;name Replicator h\(hop)
        \(credit("Replicator template inspired by Chip Wendell's Mice (1986)."))
        ;strategy Copy myself \(hop) ahead, SPL a child into the copy, repeat.
        STEP    EQU     \(hop)
                ORG     top
        src     DAT     #0, #0
        dst     DAT     #0, #0
        hop     DAT     #0, #STEP
        top     MOV.AB  #0, $src
                MOV.B   $hop, $dst
        loop    MOV.I   @src, @dst
                ADD.AB  #1, $src
                ADD.AB  #1, $dst
                SEQ.AB  #14, $src
                JMP     $loop
                SUB.AB  #11, $dst
                SPL     @dst, $0
                ADD.AB  #STEP, $hop
                JMP     $top
                END
        """
    }

    /// Three-headed imp ring for a given core size. The spacing satisfies
    /// 3·S ≡ 1 (mod M) — the "imp number" — and the launcher's ∓1 plant
    /// offsets compensate launch skew so the steady queue order is exactly
    /// head1, head2, head3. Returns nil when no integer spacing exists
    /// (core sizes divisible by 3). Generalizing the boot to n heads is a
    /// genuinely fiddly exercise — left for the workbench.
    public static func impRingTemplate(coreSize: Int) -> String? {
        var spacing: Int? = nil
        for k in 1...2 where (k * coreSize + 1) % 3 == 0 {
            spacing = (k * coreSize + 1) / 3
            break
        }
        guard let s = spacing else { return nil }
        return """
        ;redcode-94
        ;name Imp Ring x3
        \(credit("Three-point launcher template based on Anders Ivner's 1992 imp ring."))
        ;strategy Three heads spaced S = \(s) apart (3·S ≡ 1 mod \(coreSize)),
        ;strategy each paving the path of the head behind it.
        S       EQU     \(s)
                ORG     start
        start   MOV.I   $imp, $imp-(S+1)
                MOV.I   $imp, $imp+(S-1)
                SPL     $imp-(S+1), $0
                SPL     $imp+(S-1), $0
                JMP     $imp
        imp     MOV.I   $0, $S
                END
        """
    }
}
