// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import std.algorithm : all, canFind;
import std.ascii : isDigit, isWhite;
import core.stdc.stdlib : strtod;
import std.format : format;
import std.math : fmod, isFinite, pow;
import std.stdio;

enum MAX_LEN = 1000;   // longer lines are a syntax error
enum MAX_DEPTH = 100;  // deeper nesting is a syntax error
immutable ubyte[] ALLOWED = cast(immutable(ubyte)[]) "0123456789+-*/%^(). \t";

class CalcError : Exception
{
    this(string msg) { super(msg); }
}

struct Parser
{
    string s;  // expression
    size_t p;  // current position
    int depth; // open ( + unary signs + pending ^

    void nest(int step)
    {
        depth += step;
        if (depth > MAX_DEPTH) throw new CalcError("syntax");
    }

    char peek()
    {
        while (p < s.length && isWhite(s[p])) p++;
        return p < s.length ? s[p] : '\0';
    }

    bool digitAt(size_t i) { return i < s.length && isDigit(s[i]); }

    double expr() // + -
    {
        double v = term();
        for (char c = peek(); c == '+' || c == '-'; c = peek())
        {
            p++;
            v = c == '+' ? v + term() : v - term();
        }
        return v;
    }

    double term() // * / %
    {
        double v = unary();
        for (char c = peek(); c == '*' || c == '/' || c == '%'; c = peek())
        {
            p++;
            double r = unary();
            if (c == '*') v *= r;
            else if (r == 0) throw new CalcError("division by zero");
            else v = c == '/' ? v / r : fmod(v, r);
        }
        return v;
    }

    double unary() // - +
    {
        char c = peek();
        if (c != '-' && c != '+') return power();
        p++;
        nest(1);
        double v = unary();
        nest(-1);
        return c == '-' ? -v : v;
    }

    double power() // ^ (right-associative)
    {
        double base = primary();
        if (peek() != '^') return base;
        p++;
        nest(1);
        double r = pow(base, unary());
        nest(-1);
        if (!isFinite(r)) throw new CalcError("math");
        return r;
    }

    double primary()
    {
        char c = peek();
        if (c == '(')
        {
            p++;
            nest(1);
            double v = expr();
            if (peek() != ')') throw new CalcError("syntax");
            p++;
            nest(-1);
            return v;
        }
        if (digitAt(p) || (c == '.' && digitAt(p + 1)))
        {
            size_t start = p;
            while (digitAt(p)) p++;
            if (p < s.length && s[p] == '.') p++;
            while (digitAt(p)) p++;
            // to!double throws on too big/small values, so use C strtod (only digits and '.' here)
            double v = strtod((s[start .. p] ~ '\0').ptr, null);
            if (!v.isFinite) throw new CalcError("math");  // too big for a double
            return v;
        }
        throw new CalcError("syntax");
    }
}

string evaluate(string text)
{
    try
    {
        auto parser = Parser(text);
        double v = parser.expr();
        if (parser.peek() != '\0') throw new CalcError("syntax");
        if (!isFinite(v)) throw new CalcError("math");
        return format("%.12g", v + 0.0); // + 0.0 turns -0 into 0
    }
    catch (CalcError e)
    {
        return "Error: " ~ e.msg;
    }
}

version (Windows)
{
    extern (C) int _isatty(int);
    bool stdinIsTerminal() { return _isatty(0) != 0; }
}
else
{
    import core.sys.posix.unistd : isatty;
    bool stdinIsTerminal() { return isatty(0) != 0; }
}

// b without leading and trailing spaces and tabs, as a string
string trim(const(ubyte)[] b)
{
    while (b.length && (b[0] == ' ' || b[0] == '\t')) b = b[1 .. $];
    while (b.length && (b[$ - 1] == ' ' || b[$ - 1] == '\t')) b = b[0 .. $ - 1];
    return cast(string) b.idup;
}

void main(string[] args)
{
    bool interactive = stdinIsTerminal() && !args.canFind("--batch");
    if (interactive) write("Calculator (D). Type an expression, q to quit.\n> ");
    stdout.flush();
    foreach (line; stdin.byLineCopy)
    {
        // work on raw bytes: a plain string range would decode UTF-8 and throw on bad input
        auto b = cast(const(ubyte)[]) line;
        if (b.length && b[$ - 1] == '\r') b = b[0 .. $ - 1];  // Windows line ending
        bool blank = b.all!(c => c == ' ' || c == '\t');
        if (interactive && ["q", "quit", "exit"].canFind(trim(b))) break;
        if (blank) { /* nothing to do */ }
        else if (b.length > MAX_LEN || !b.all!(c => ALLOWED.canFind(c))) writeln("Error: syntax");
        else writeln(evaluate(cast(string) b.idup));
        if (interactive) write("> ");
        stdout.flush();
    }
}
