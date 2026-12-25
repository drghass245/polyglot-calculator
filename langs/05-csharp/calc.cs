// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

static class Calc
{
    // ---------- parser ----------

    const int MaxLen = 1000;   // longer lines are a syntax error
    const int MaxDepth = 100;  // deeper nesting of ( unary-signs ^ is a syntax error

    class CalcError(string message) : Exception(message);

    class Parser
    {
        readonly List<string> tokens;
        int pos;
        int depth;

        void Nest(int step)
        {
            depth += step;
            if (depth > MaxDepth) throw new CalcError("syntax");
        }

        public Parser(string text) =>
            tokens = Regex.Matches(text, @"[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]").Select(m => m.Value).ToList();

        string Peek() => pos < tokens.Count ? tokens[pos] : "";
        string Take() { var t = Peek(); pos++; return t; }
        public bool AtEnd => pos >= tokens.Count;

        public double Expr() // + -
        {
            double v = Term();
            while (Peek() is "+" or "-")
                v = Take() == "+" ? v + Term() : v - Term();
            return v;
        }
        double Term() // * / %
        {
            double v = Unary();
            while (Peek() is "*" or "/" or "%")
            {
                string op = Take();
                double r = Unary();
                if (op == "*") v *= r;
                else if (r == 0) throw new CalcError("division by zero");
                else v = op == "/" ? v / r : v % r; // C# % has the sign of the dividend, like fmod
            }
            return v;
        }
        double Unary() // - +
        {
            if (Peek() is "-" or "+")
            {
                bool neg = Take() == "-";
                Nest(1);
                double v = Unary();
                Nest(-1);
                return neg ? -v : v;
            }
            return Power();
        }
        double Power() // ^ (right-associative)
        {
            double b = Primary();
            if (Peek() != "^") return b;
            Take();
            Nest(1);
            double e = Unary();
            Nest(-1);
            double r = Math.Pow(b, e);
            if (!double.IsFinite(r)) throw new CalcError("math");
            return r;
        }
        double Primary()
        {
            string t = Take();
            if (t == "(")
            {
                Nest(1);
                double v = Expr();
                if (Take() != ")") throw new CalcError("syntax");
                Nest(-1);
                return v;
            }
            if (Regex.IsMatch(t, @"^([0-9]+\.?[0-9]*|\.[0-9]+)$"))
            {
                double v = double.Parse(t, CultureInfo.InvariantCulture);
                if (double.IsInfinity(v)) throw new CalcError("math"); // too big for a double
                return v;
            }
            throw new CalcError("syntax");
        }
    }

    static string Evaluate(string text)
    {
        if (text.Length > MaxLen || !Regex.IsMatch(text, @"^[0-9+\-*/%^(). \t]*\z")) return "Error: syntax";
        try
        {
            var p = new Parser(text);
            double v = p.Expr();
            if (!p.AtEnd) throw new CalcError("syntax");
            if (!double.IsFinite(v)) throw new CalcError("math");
            return Format(v);
        }
        catch (CalcError e)
        {
            return "Error: " + e.Message;
        }
    }

    // Same output as C printf("%.12g").
    static string Format(double v)
    {
        if (v == 0) return "0";
        var inv = CultureInfo.InvariantCulture;
        string s = v.ToString("E11", inv); // d.dddddddddddE+ddd
        int e = s.IndexOf('E'), exp = int.Parse(s[(e + 1)..], inv);
        if (exp < -4 || exp >= 12)
            return s[..e].TrimEnd('0').TrimEnd('.') + "e" + (exp < 0 ? "-" : "+") + Math.Abs(exp).ToString("00");
        s = v.ToString("F" + (11 - exp), inv);
        return s.Contains('.') ? s.TrimEnd('0').TrimEnd('.') : s;
    }

    // Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
    static string? ReadLine(StreamReader input)
    {
        var sb = new StringBuilder();
        int c = input.Read();
        if (c < 0) return null;
        for (; c >= 0 && c != '\n'; c = input.Read()) sb.Append((char)c);
        if (sb.Length > 0 && sb[^1] == '\r') sb.Length--;
        return sb.ToString();
    }

    static void Batch()
    {
        var input = new StreamReader(Console.OpenStandardInput(), Encoding.Latin1);
        var out_ = new StringBuilder();
        for (string? line; (line = ReadLine(input)) != null;)
            if (line.Trim(' ', '\t') != "") out_.Append(Evaluate(line)).Append('\n');
        Console.Out.Write(out_.ToString());
    }

    // ---------- terminal UI ----------

    static readonly string[][] Buttons =
    [
        ["C", "(", ")", "<"], ["7", "8", "9", "/"], ["4", "5", "6", "*"],
        ["1", "2", "3", "-"], ["0", ".", "%", "+"], ["^", "="],
    ];
    const int Width = 23;

    static string Fit(string s) => (s.Length > Width ? s[^Width..] : s).PadLeft(Width);

    static void Draw(string expr, string result, string lit)
    {
        string line = "+" + new string('-', Width) + "+\n";
        var o = new StringBuilder("\x1b[H\x1b[2J" + line);
        o.Append('|').Append(Fit(expr)).Append("|\n|").Append(Fit(result)).Append("|\n").Append(line);
        foreach (var row in Buttons)
        {
            o.Append(string.Join(" ", row.Select(b =>
            {
                string text = b == "=" ? "[       =       ]" : $"[ {b} ]";
                return b == lit ? "\x1b[7m" + text + "\x1b[0m" : text;
            })));
            o.Append("\n\n");
        }
        o.Append("Enter: =  Backspace: <  c: C  Esc: quit");
        Console.Write(o.ToString().Replace("\n", "\r\n"));
    }

    static void Tui()
    {
        string expr = "", result = "", lit = "";
        bool done = false; // result of the last "=" is shown
        while (true)
        {
            Draw(expr, result, lit);
            var k = Console.ReadKey(true);
            if (k.Key == ConsoleKey.Escape || k.KeyChar == '\x03') return;
            string key = k.Key switch
            {
                ConsoleKey.Enter => "=",
                ConsoleKey.Backspace => "<",
                _ => k.KeyChar == 'c' ? "C" : k.KeyChar.ToString(),
            };
            lit = "";
            if (!"C()<0123456789.+-*/%^=".Contains(key)) continue; // also skips arrows ('\0')
            lit = key;
            if (key == "C")
            {
                expr = result = "";
                done = false;
            }
            else if (key == "=")
            {
                if (expr != "") { result = Evaluate(expr); done = true; }
            }
            else if (done) // start a new expression; an operator continues from the result
            {
                expr = "+-*/%^".Contains(key) && !result.StartsWith("Error") ? result + key
                     : key == "<" ? "" : key;
                result = "";
                done = false;
            }
            else if (key == "<")
            {
                if (expr != "") expr = expr[..^1];
            }
            else expr += key;
        }
    }

    [DllImport("kernel32")] static extern IntPtr GetStdHandle(int id);
    [DllImport("kernel32")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32")] static extern bool SetConsoleMode(IntPtr h, uint mode);

    static void Main(string[] args)
    {
        if (args.Contains("--batch") || Console.IsInputRedirected) { Batch(); return; }
        if (OperatingSystem.IsWindows()) // enable ANSI escape codes in the console
        {
            IntPtr h = GetStdHandle(-11);
            if (GetConsoleMode(h, out uint mode)) SetConsoleMode(h, mode | 0x0004);
        }
        Console.TreatControlCAsInput = true;
        Console.Write("\x1b[?1049h\x1b[?25l"); // alternate screen, hide cursor
        try { Tui(); }
        finally { Console.Write("\x1b[?25h\x1b[?1049l"); }
    }
}
