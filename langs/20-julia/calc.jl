# Basic calculator: REPL, or batch mode with --batch / piped stdin.
using Printf

struct CalcError <: Exception
    msg::String
end

const MAX_LEN = 1000   # longer lines are a syntax error
const MAX_DEPTH = 100  # deeper nesting of ( unary-signs ^ is a syntax error
const ALLOWED = Vector{UInt8}("0123456789+-*/%^(). \t")

mutable struct Parser
    tokens::Vector{String}
    pos::Int
    depth::Int
end

Parser(text) = Parser([m.match for m in eachmatch(r"[0-9]+\.?[0-9]*|\.[0-9]+|\S", text)], 1, 0)

function nest(p::Parser, step)
    p.depth += step
    p.depth > MAX_DEPTH && throw(CalcError("syntax"))
end

peek(p::Parser) = p.pos <= length(p.tokens) ? p.tokens[p.pos] : ""
function take(p::Parser)
    t = peek(p)
    p.pos += 1
    t
end

function expr(p) # + -
    v = term(p)
    while peek(p) in ("+", "-")
        v = take(p) == "+" ? v + term(p) : v - term(p)
    end
    v
end

function term(p) # * / %
    v = unary(p)
    while peek(p) in ("*", "/", "%")
        op = take(p)
        r = unary(p)
        if op == "*"
            v *= r
        elseif r == 0
            throw(CalcError("division by zero"))
        elseif op == "/"
            v /= r
        else
            v = rem(v, r) # sign of the dividend, like C fmod
        end
    end
    v
end

function unary(p) # - +
    if peek(p) in ("-", "+")
        sign = take(p)
        nest(p, 1)
        v = unary(p)
        nest(p, -1)
        return sign == "-" ? -v : v
    end
    power(p)
end

function power(p) # ^ (right-associative)
    base = primary(p)
    peek(p) == "^" || return base
    take(p)
    nest(p, 1)
    e = unary(p)
    nest(p, -1)
    r = try
        base^e
    catch err
        err isa DomainError ? NaN : rethrow()
    end
    isfinite(r) || throw(CalcError("math"))
    r
end

function primary(p)
    t = take(p)
    if t == "("
        nest(p, 1)
        v = expr(p)
        take(p) == ")" || throw(CalcError("syntax"))
        nest(p, -1)
        return v
    end
    if occursin(r"^([0-9]+\.?[0-9]*|\.[0-9]+)$", t)
        v = tryparse(Float64, t)
        if v === nothing # out of range: too big (integer part not all zeros) or too small
            all(==('0'), first(split(t, '.'))) && return 0.0
            throw(CalcError("math"))
        end
        isinf(v) && throw(CalcError("math")) # too big for a double
        return v
    end
    throw(CalcError("syntax"))
end

# bytes is one input line as raw bytes (it may be invalid UTF-8)
function evaluate(bytes::Vector{UInt8})
    if length(bytes) > MAX_LEN || !all(b -> b in ALLOWED, bytes)
        return "Error: syntax"
    end
    text = String(copy(bytes))
    try
        p = Parser(text)
        v = expr(p)
        p.pos <= length(p.tokens) && throw(CalcError("syntax"))
        isfinite(v) || throw(CalcError("math"))
        @sprintf("%.12g", v + 0.0) # + 0.0 turns -0 into 0
    catch err
        err isa CalcError ? "Error: " * err.msg : rethrow()
    end
end

function main()
    interactive = isa(stdin, Base.TTY) && !("--batch" in ARGS)
    interactive && print("Calculator (Julia). Type an expression, q to quit.\n> ")
    while !eof(stdin)
        line = readuntil(stdin, UInt8('\n'))
        !isempty(line) && line[end] == UInt8('\r') && pop!(line)
        w = String(copy(line))
        interactive && strip(w) in ("q", "quit", "exit") && break
        all(b -> b == UInt8(' ') || b == UInt8('\t'), line) || println(evaluate(line))
        interactive && print("> ")
        flush(stdout)
    end
end

main()
