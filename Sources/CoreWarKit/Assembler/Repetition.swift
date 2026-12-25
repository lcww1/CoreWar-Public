/// Pass A walks the original lines, rewinding at ROF instead of materialising
/// expanded source. Budgets are shared across nested blocks, even empty ones.
struct Repetition {
    private struct Block {
        let line: Int
        let counter: String?
        let count: Int
        var iteration = 1
    }

    private var stack: [Block] = []
    private(set) var counters: [String: Int] = [:]
    private var visits = 8192
    private var bytes = 512 * 1024
    private var skippedDepth = 0

    var openLine: Int? { stack.last?.line }
    var skipping: Bool { skippedDepth > 0 }

    mutating func charge(_ line: String) throws(ExpressionError) {
        guard !stack.isEmpty else { return }
        guard visits > 0, line.utf8.count <= bytes else {
            throw ExpressionError(message: "FOR expansion exceeds 8192 line visits or 512 KiB")
        }
        visits -= 1
        bytes -= line.utf8.count
    }

    mutating func begin(line: Int, counter: String?, count: Int) throws(ExpressionError) {
        guard stack.count < 16 else { throw ExpressionError(message: "FOR nesting exceeds 16 levels") }
        guard count <= 1024 else { throw ExpressionError(message: "FOR count exceeds 1024") }
        stack.append(Block(line: line, counter: counter, count: count))
        if count <= 0 { skippedDepth = 1 }
        else if let counter { counters[counter] = 1 }
    }

    // FOR 0 is also a block comment. Only balance directives in the body.
    mutating func skip(_ directive: String?) throws(ExpressionError) {
        if directive == "FOR" {
            guard stack.count + skippedDepth <= 16 else {
                throw ExpressionError(message: "FOR nesting exceeds 16 levels")
            }
            skippedDepth += 1
        } else if directive == "ROF" {
            skippedDepth -= 1
            if !skipping { stack.removeLast() }
        }
    }

    mutating func finish(next: inout Int) throws(ExpressionError) {
        guard var block = stack.popLast() else {
            throw ExpressionError(message: "ROF without a matching FOR")
        }
        if block.iteration < block.count {
            block.iteration += 1
            stack.append(block)
            if let counter = block.counter { counters[counter] = block.iteration }
            next = block.line // one-based FOR line = zero-based first body index
        } else if let counter = block.counter {
            counters[counter] = nil
        }
    }

    /// The same token rules apply to generated labels, operands and EQU text.
    /// A single & joins an index to an identifier. Never consume logical &&.
    static func substitute(_ text: String, counters: [String: Int]) -> String {
        guard !counters.isEmpty else { return text }
        var result = ""
        var rest = text[...]
        func appendIndex(_ index: Int) {
            if index < 10 { result.append("0") }
            result += String(index)
        }
        while let first = rest.first {
            guard first.isLetter || first == "_" else {
                result.append(rest.removeFirst())
                continue
            }
            let token = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
            rest = rest[token.endIndex...]
            if rest.first == "&", rest.dropFirst().first != "&" {
                // The base is a literal identifier even if it is itself a
                // counter name (i&i defines i01, i02, ...). Only an identifier
                // can start a join, so 1&i remains a malformed expression.
                result.append(contentsOf: token)
                while rest.first == "&" {
                    let suffix = rest.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    guard let index = counters[String(suffix)] else { break }
                    appendIndex(index)
                    rest = rest[suffix.endIndex...]
                }
            } else if result.last != ".", let index = counters[String(token)] {
                // A counter named I must not turn MOV.I into MOV.01.
                appendIndex(index)
            } else {
                result.append(contentsOf: token)
            }
        }
        return result
    }
}
