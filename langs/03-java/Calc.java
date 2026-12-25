// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.foreign.Arena;
import java.lang.foreign.FunctionDescriptor;
import java.lang.foreign.Linker;
import java.lang.foreign.MemorySegment;
import java.lang.foreign.SymbolLookup;
import java.lang.invoke.MethodHandle;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.math.MathContext;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static java.lang.foreign.ValueLayout.ADDRESS;
import static java.lang.foreign.ValueLayout.JAVA_INT;

public class Calc {

    // ---------- parser ----------

    static class CalcError extends RuntimeException {
        CalcError(String message) { super(message); }
    }

    static final Pattern TOKEN = Pattern.compile("[0-9]+\\.?[0-9]*|\\.[0-9]+|[^ \t]");
    static final Pattern NUMBER = Pattern.compile("[0-9]+\\.?[0-9]*|\\.[0-9]+");
    static final Pattern ALLOWED = Pattern.compile("[0-9+\\-*/%^(). \t]*");
    static final int MAX_LEN = 1000;   // longer lines are a syntax error
    static final int MAX_DEPTH = 100;  // deeper nesting of ( unary-signs ^ is a syntax error

    static class Parser {
        final List<String> tokens = new ArrayList<>();
        int pos = 0;
        int depth = 0;

        Parser(String text) {
            Matcher m = TOKEN.matcher(text);
            while (m.find()) tokens.add(m.group());
        }
        void nest(int step) {
            depth += step;
            if (depth > MAX_DEPTH) throw new CalcError("syntax");
        }
        String peek() { return pos < tokens.size() ? tokens.get(pos) : ""; }
        String take() { String t = peek(); pos++; return t; }

        double expr() { // + -
            double v = term();
            while (peek().equals("+") || peek().equals("-"))
                v = take().equals("+") ? v + term() : v - term();
            return v;
        }
        double term() { // * / %
            double v = unary();
            while (peek().equals("*") || peek().equals("/") || peek().equals("%")) {
                String op = take();
                double r = unary();
                if (op.equals("*")) v *= r;
                else if (r == 0) throw new CalcError("division by zero");
                else v = op.equals("/") ? v / r : v % r; // Java % has the sign of the dividend, like fmod
            }
            return v;
        }
        double unary() { // - +
            if (peek().equals("-") || peek().equals("+")) {
                boolean neg = take().equals("-");
                nest(1);
                double v = unary();
                nest(-1);
                return neg ? -v : v;
            }
            return power();
        }
        double power() { // ^ (right-associative)
            double base = primary();
            if (!peek().equals("^")) return base;
            take();
            nest(1);
            double exp = unary();
            nest(-1);
            double r = Math.pow(base, exp);
            if (!Double.isFinite(r)) throw new CalcError("math");
            return r;
        }
        double primary() {
            String t = take();
            if (t.equals("(")) {
                nest(1);
                double v = expr();
                if (!take().equals(")")) throw new CalcError("syntax");
                nest(-1);
                return v;
            }
            if (NUMBER.matcher(t).matches()) {
                double v = Double.parseDouble(t);
                if (Double.isInfinite(v)) throw new CalcError("math"); // too big for a double
                return v;
            }
            throw new CalcError("syntax");
        }
    }

    static String evaluate(String text) {
        if (text.length() > MAX_LEN || !ALLOWED.matcher(text).matches()) return "Error: syntax";
        try {
            Parser p = new Parser(text);
            double v = p.expr();
            if (p.pos < p.tokens.size()) throw new CalcError("syntax");
            if (!Double.isFinite(v)) throw new CalcError("math");
            return format(v);
        } catch (CalcError e) {
            return "Error: " + e.getMessage();
        }
    }

    // Same output as C printf("%.12g").
    static String format(double v) {
        if (v == 0) return "0";
        BigDecimal d = new BigDecimal(v).round(new MathContext(12, RoundingMode.HALF_EVEN)).stripTrailingZeros();
        int exp = d.precision() - d.scale() - 1;
        if (exp >= -4 && exp < 12) return d.toPlainString();
        String digits = d.unscaledValue().abs().toString();
        String mant = (v < 0 ? "-" : "") + digits.charAt(0) + (digits.length() > 1 ? "." + digits.substring(1) : "");
        return mant + "e" + (exp < 0 ? "-" : "+") + (Math.abs(exp) < 10 ? "0" : "") + Math.abs(exp);
    }

    // Lines end at \n only; one trailing \r is dropped.
    static String readLine(BufferedReader in) throws Exception {
        StringBuilder sb = new StringBuilder();
        int c;
        while ((c = in.read()) != -1 && c != '\n') sb.append((char) c);
        if (c == -1 && sb.length() == 0) return null;
        if (sb.length() > 0 && sb.charAt(sb.length() - 1) == '\r') sb.setLength(sb.length() - 1);
        return sb.toString();
    }

    static void batch() throws Exception {
        // Latin-1: one char per byte, so invalid UTF-8 cannot throw
        BufferedReader in = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.ISO_8859_1));
        StringBuilder out = new StringBuilder();
        for (String line; (line = readLine(in)) != null; )
            if (!line.replaceAll("[ \t]", "").isEmpty()) out.append(evaluate(line)).append('\n');
        System.out.print(out);
        System.out.flush();
    }

    // ---------- raw keyboard mode via OS calls (Foreign Function API) ----------

    static final Linker LINKER = Linker.nativeLinker();
    static final boolean WINDOWS = System.getProperty("os.name").startsWith("Windows");

    static MethodHandle fn(SymbolLookup lib, String name, FunctionDescriptor desc) {
        return LINKER.downcallHandle(lib.find(name).orElseThrow(), desc);
    }

    /** Switches the terminal to raw mode; returns an action that restores it. */
    static Runnable makeRaw(Arena arena) throws Throwable {
        if (WINDOWS) {
            SymbolLookup k32 = SymbolLookup.libraryLookup("kernel32", arena);
            MethodHandle getStd = fn(k32, "GetStdHandle", FunctionDescriptor.of(ADDRESS, JAVA_INT));
            MethodHandle getMode = fn(k32, "GetConsoleMode", FunctionDescriptor.of(JAVA_INT, ADDRESS, ADDRESS));
            MethodHandle setMode = fn(k32, "SetConsoleMode", FunctionDescriptor.of(JAVA_INT, ADDRESS, JAVA_INT));
            MemorySegment in = (MemorySegment) getStd.invoke(-10), out = (MemorySegment) getStd.invoke(-11);
            MemorySegment inMode = arena.allocate(JAVA_INT), outMode = arena.allocate(JAVA_INT);
            int ignored = (int) getMode.invoke(in, inMode);
            ignored = (int) getMode.invoke(out, outMode);
            int savedIn = inMode.get(JAVA_INT, 0), savedOut = outMode.get(JAVA_INT, 0);
            ignored = (int) setMode.invoke(in, 0x0200);          // virtual terminal input only
            ignored = (int) setMode.invoke(out, savedOut | 0x0004); // ANSI escape codes
            return () -> {
                try {
                    int r = (int) setMode.invoke(in, savedIn);
                    r = (int) setMode.invoke(out, savedOut);
                } catch (Throwable e) { throw new RuntimeException(e); }
            };
        }
        SymbolLookup libc = LINKER.defaultLookup();
        MethodHandle get = fn(libc, "tcgetattr", FunctionDescriptor.of(JAVA_INT, JAVA_INT, ADDRESS));
        MethodHandle set = fn(libc, "tcsetattr", FunctionDescriptor.of(JAVA_INT, JAVA_INT, JAVA_INT, ADDRESS));
        MemorySegment saved = arena.allocate(64), raw = arena.allocate(64);
        int ignored = (int) get.invoke(0, saved);
        raw.copyFrom(saved);
        int lflag = raw.get(JAVA_INT, 12);       // c_lflag
        raw.set(JAVA_INT, 12, lflag & ~0b1011);  // clear ISIG, ICANON, ECHO
        ignored = (int) set.invoke(0, 0, raw);
        return () -> {
            try { int r = (int) set.invoke(0, 0, saved); } catch (Throwable e) { throw new RuntimeException(e); }
        };
    }

    // ---------- terminal UI ----------

    static final String[][] BUTTONS = {
        {"C", "(", ")", "<"}, {"7", "8", "9", "/"}, {"4", "5", "6", "*"},
        {"1", "2", "3", "-"}, {"0", ".", "%", "+"}, {"^", "="},
    };
    static final int WIDTH = 23;

    static String fit(String s) {
        if (s.length() > WIDTH) s = s.substring(s.length() - WIDTH);
        return " ".repeat(WIDTH - s.length()) + s;
    }

    static void draw(String expr, String result, String lit) {
        String line = "+" + "-".repeat(WIDTH) + "+\n";
        StringBuilder out = new StringBuilder("\u001b[H\u001b[2J" + line);
        out.append('|').append(fit(expr)).append("|\n|").append(fit(result)).append("|\n").append(line);
        for (String[] row : BUTTONS) {
            for (int i = 0; i < row.length; i++) {
                String text = row[i].equals("=") ? "[       =       ]" : "[ " + row[i] + " ]";
                if (i > 0) out.append(' ');
                out.append(row[i].equals(lit) ? "\u001b[7m" + text + "\u001b[0m" : text);
            }
            out.append("\n\n");
        }
        out.append("Enter: =  Backspace: <  c: C  Esc: quit");
        System.out.print(out.toString().replace("\n", "\r\n"));
        System.out.flush();
    }

    static void tui() throws Exception {
        String expr = "", result = "", lit = "";
        boolean done = false; // result of the last "=" is shown
        byte[] buf = new byte[64];
        while (true) {
            draw(expr, result, lit);
            int n = System.in.read(buf);
            if (n <= 0) return;
            String chunk = new String(buf, 0, n);
            if (chunk.equals("\u001b") || chunk.equals("\u0003")) return;
            lit = "";
            if (chunk.startsWith("\u001b")) continue; // arrows, F-keys
            for (char ch : chunk.toCharArray()) {
                String key = switch (ch) {
                    case '\r', '\n' -> "=";
                    case 127, '\b' -> "<";
                    case 'c' -> "C";
                    default -> String.valueOf(ch);
                };
                if (!"C()<0123456789.+-*/%^=".contains(key)) { lit = ""; continue; }
                lit = key;
                if (key.equals("C")) {
                    expr = ""; result = ""; done = false;
                } else if (key.equals("=")) {
                    if (!expr.isEmpty()) { result = evaluate(expr); done = true; }
                } else if (done) { // start a new expression; an operator continues from the result
                    if ("+-*/%^".contains(key) && !result.startsWith("Error")) expr = result + key;
                    else expr = key.equals("<") ? "" : key;
                    result = "";
                    done = false;
                } else if (key.equals("<")) {
                    if (!expr.isEmpty()) expr = expr.substring(0, expr.length() - 1);
                } else {
                    expr += key;
                }
            }
        }
    }

    public static void main(String[] args) throws Throwable {
        boolean isBatch = System.console() == null || !System.console().isTerminal();
        for (String a : args) if (a.equals("--batch")) isBatch = true;
        if (isBatch) { batch(); return; }
        try (Arena arena = Arena.ofConfined()) {
            Runnable restore = makeRaw(arena);
            System.out.print("\u001b[?1049h\u001b[?25l"); // alternate screen, hide cursor
            try {
                tui();
            } finally {
                System.out.print("\u001b[?25h\u001b[?1049l");
                System.out.flush();
                restore.run();
            }
        }
    }
}
