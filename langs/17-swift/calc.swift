// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import Foundation

struct CalcError: Error { let message: String }

let maxLen = 1000    // longer lines are a syntax error
let maxDepth = 100   // deeper nesting of ( unary-signs ^ is a syntax error
let allowed = Array("0123456789+-*/%^(). \t".utf8)

struct Parser {
    let s: [UInt8]   // expression bytes
    var p = 0        // current position
    var depth = 0    // open ( + unary signs + ^ operators being read

    init(_ bytes: [UInt8]) { s = bytes }

    mutating func nest(_ step: Int) throws {
        depth += step
        if depth > maxDepth { throw CalcError(message: "syntax") }
    }

    mutating func peek() -> UInt8 {
        while p < s.count, s[p] == 32 || s[p] == 9 || s[p] == 13 || s[p] == 10 { p += 1 }
        return p < s.count ? s[p] : 0
    }

    func isDigit(_ i: Int) -> Bool { i < s.count && s[i] >= 48 && s[i] <= 57 }

    mutating func expr() throws -> Double { // + -
        var v = try term()
        while true {
            let c = peek()
            if c != UInt8(ascii: "+") && c != UInt8(ascii: "-") { return v }
            p += 1
            let r = try term()
            v = c == UInt8(ascii: "+") ? v + r : v - r
        }
    }

    mutating func term() throws -> Double { // * / %
        var v = try unary()
        while true {
            let c = peek()
            if c != UInt8(ascii: "*") && c != UInt8(ascii: "/") && c != UInt8(ascii: "%") { return v }
            p += 1
            let r = try unary()
            if c == UInt8(ascii: "*") { v *= r }
            else if r == 0 { throw CalcError(message: "division by zero") }
            else if c == UInt8(ascii: "/") { v /= r }
            else { v = fmod(v, r) } // sign of the dividend
        }
    }

    mutating func unary() throws -> Double { // - +
        let c = peek()
        if c == UInt8(ascii: "-") || c == UInt8(ascii: "+") {
            p += 1
            try nest(1)
            let v = try unary()
            try nest(-1)
            return c == UInt8(ascii: "-") ? -v : v
        }
        return try power()
    }

    mutating func power() throws -> Double { // ^ (right-associative)
        let base = try primary()
        if peek() != UInt8(ascii: "^") { return base }
        p += 1
        try nest(1)
        let exp = try unary()
        try nest(-1)
        let r = pow(base, exp)
        if !r.isFinite { throw CalcError(message: "math") }
        return r
    }

    mutating func primary() throws -> Double {
        let c = peek()
        if c == UInt8(ascii: "(") {
            p += 1
            try nest(1)
            let v = try expr()
            if peek() != UInt8(ascii: ")") { throw CalcError(message: "syntax") }
            p += 1
            try nest(-1)
            return v
        }
        if isDigit(p) || (c == UInt8(ascii: ".") && isDigit(p + 1)) {
            let start = p
            while isDigit(p) { p += 1 }
            if p < s.count && s[p] == UInt8(ascii: ".") { p += 1 }
            while isDigit(p) { p += 1 }
            var text = String(decoding: s[start..<p], as: UTF8.self)
            if text.hasSuffix(".") { text += "0" }   // Double("5.") is nil
            if text.hasPrefix(".") { text = "0" + text }
            let v = Double(text)!
            if v.isInfinite { throw CalcError(message: "math") }   // too big for a double
            return v
        }
        throw CalcError(message: "syntax")
    }
}

func evaluate(_ bytes: [UInt8]) -> String {
    if bytes.count > maxLen || bytes.contains(where: { !allowed.contains($0) && !($0 >= 48 && $0 <= 57) }) {
        return "Error: syntax"
    }
    var parser = Parser(bytes)
    do {
        let v = try parser.expr()
        if parser.peek() != 0 { throw CalcError(message: "syntax") }
        if !v.isFinite { throw CalcError(message: "math") }
        return String(format: "%.12g", v + 0.0) // + 0.0 turns -0 into 0
    } catch let e as CalcError {
        return "Error: " + e.message
    } catch {
        return "Error: syntax"
    }
}

let interactive = isatty(0) != 0 && !CommandLine.arguments.contains("--batch")
if interactive { print("Calculator (Swift). Type an expression, q to quit.\n> ", terminator: "") }
// Reads one line as raw bytes (no UTF-8 decoding); nil at end of input.
func readBytes() -> [UInt8]? {
    var line: [UInt8] = []
    var c = getchar()
    if c == EOF { return nil }
    while c != EOF && c != 10 {
        line.append(UInt8(truncatingIfNeeded: c))
        c = getchar()
    }
    if line.last == 13 { line.removeLast() }
    return line
}

while let line = readBytes() {
    let blank = line.allSatisfy { $0 == 32 || $0 == 9 }
    if interactive && ["q", "quit", "exit"].contains(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)) { break }
    if !blank { print(evaluate(line)) }
    if interactive { print("> ", terminator: "") }
    fflush(stdout)
}
