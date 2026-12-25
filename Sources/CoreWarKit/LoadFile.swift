/// Canonical load-file text (engine-spec §7): fully explicit instructions,
/// one per line, with an ORG marker. This is the stable interchange format —
/// importable by this assembler and by pMARS for golden tests, and the basis
/// of the editor's "assembled view".
///
/// Always tagged `;redcode-94` — even for warriors assembled under '88 or
/// the Dewdney '84 dialect. Instructions carry explicit modifiers here, so a
/// dialect tag would make the output reject itself on re-assembly; the
/// assembled form is '94 load code regardless of source dialect. The '84
/// historicals DJZ/JMG survive the tag because '94 assembly accepts them
/// with a warning (engine-spec §6).

public enum LoadFile {
    public static func text(for warrior: AssembledWarrior) -> String {
        var lines: [String] = [";redcode-94"]
        if let name = warrior.metadata.name { lines.append(";name \(name)") }
        if let author = warrior.metadata.author { lines.append(";author \(author)") }
        if let origin = warrior.metadata.origin { lines.append(";origin \(origin)") }
        lines.append("ORG \(warrior.orgOffset)")
        for instruction in warrior.code {
            lines.append(instruction.description)
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
