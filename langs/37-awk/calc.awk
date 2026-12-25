# Basic calculator in awk (gawk): REPL, or batch mode with --batch.
# Run: gawk -b -f calc.awk [--batch]

function fail(msg) { if (ERR == "") ERR = msg; return 0 }
function finite(v) { return v == v && v "" !~ /inf|nan/ }

function tokenize(s,    n, t) {
    NT = 0
    while (length(s) > 0) {
        if (match(s, /^[ \t]+/)) { s = substr(s, RLENGTH + 1); continue }
        if (match(s, /^([0-9]+\.?[0-9]*|\.[0-9]+)/)) t = substr(s, 1, RLENGTH)
        else t = substr(s, 1, 1)
        TOK[++NT] = t
        s = substr(s, length(t) + 1)
    }
    POS = 1
}

function peek() { return POS <= NT ? TOK[POS] : "" }

function expr(    v, op) {                 # + -
    v = term()
    while (peek() == "+" || peek() == "-") {
        op = TOK[POS++]
        v = op == "+" ? v + term() : v - term()
    }
    return v
}

function term(    v, op, r) {              # * / %
    v = unary()
    while (peek() == "*" || peek() == "/" || peek() == "%") {
        op = TOK[POS++]
        r = unary()
        if (op == "*") v = v * r
        else if (r == 0) return fail("division by zero")
        else if (op == "/") v = v / r
        else v = v % r                      # gawk uses C fmod: sign of the dividend
    }
    return v
}

function nest(step) {                      # too deep nesting is a syntax error
    DEPTH += step
    if (DEPTH > 100) fail("syntax")
}

function unary(    sign, v) {                  # - +
    if (peek() == "-" || peek() == "+") {
        sign = TOK[POS++]
        nest(1)
        v = unary()
        nest(-1)
        return sign == "-" ? -v : v
    }
    return power()
}

function power(    b, e, r) {              # ^ (right-associative)
    b = primary()
    if (peek() != "^") return b
    POS++
    nest(1)
    e = unary()
    nest(-1)
    if (b < 0 && e != int(e)) return fail("math")
    if (b == 0 && e < 0) return fail("math")
    r = b ^ e
    if (!finite(r)) return fail("math")
    return r
}

function primary(    t, v) {
    t = peek()
    if (t == "(") {
        POS++
        nest(1)
        v = expr()
        if (peek() != ")") return fail("syntax")
        POS++
        nest(-1)
        return v
    }
    if (t ~ /^([0-9]+\.?[0-9]*|\.[0-9]+)$/) {
        POS++
        v = t + 0
        if (!finite(v)) return fail("math")   # too big for a double
        return v
    }
    return fail("syntax")
}

function evaluate(line,    v) {
    ERR = ""
    DEPTH = 0
    # gawk runs with -b, so length() counts bytes and any non-ASCII byte is "other"
    if (length(line) > 1000 || line ~ /[^0-9+*\/%^(). \t-]/) return "Error: syntax"
    tokenize(line)
    v = expr()
    if (ERR == "" && POS <= NT) fail("syntax")
    if (ERR == "" && !finite(v)) fail("math")
    if (ERR != "") return "Error: " ERR
    return sprintf("%.12g", v + 0)          # + 0 turns -0 into 0
}

BEGIN {
    interactive = 1
    for (i = 1; i < ARGC; i++) if (ARGV[i] == "--batch") { interactive = 0; delete ARGV[i] }
    if (interactive) { printf "Calculator (awk). Type an expression, q to quit.\n> "; fflush() }
}

{
    line = $0; sub(/\r$/, "", line)
    w = line; gsub(/[ \t]/, "", w)
    if (interactive && (w == "q" || w == "quit" || w == "exit")) exit
    if (w != "") print evaluate(line)
    if (interactive) printf "> "
    fflush()
}
