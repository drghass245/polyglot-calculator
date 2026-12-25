// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import groovy.transform.Field
import java.math.MathContext
import java.math.RoundingMode

@Field final int MAX_LEN = 1000  // longer lines are a syntax error

class CalcError extends RuntimeException {
    CalcError(String message) { super(message) }
}

class Parser {
    List<String> tokens
    int pos = 0
    int depth = 0
    static final int MAX_DEPTH = 100  // deeper nesting of ( unary-signs ^ is a syntax error

    Parser(String text) { tokens = (text =~ /[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/).collect { it as String } }

    void nest(int step) {
        depth += step
        if (depth > MAX_DEPTH) throw new CalcError('syntax')
    }

    String peek() { pos < tokens.size() ? tokens[pos] : '' }
    String take() { String t = peek(); pos++; t }

    double run() {
        double v = expr()
        if (pos < tokens.size()) throw new CalcError('syntax')
        v
    }

    double expr() { // + -
        double v = term()
        while (peek() in ['+', '-']) v = take() == '+' ? v + term() : v - term()
        v
    }

    double term() { // * / %
        double v = unary()
        while (peek() in ['*', '/', '%']) {
            String op = take()
            double r = unary()
            if (op == '*') v = v * r
            else if (r == 0d) throw new CalcError('division by zero')
            else if (op == '/') v = v / r
            else v = v % r // on doubles: sign of the dividend, like C fmod
        }
        v
    }

    double unary() { // - +
        if (peek() == '-' || peek() == '+') {
            boolean neg = take() == '-'
            nest(1)
            double v = unary()
            nest(-1)
            return neg ? -v : v
        }
        power()
    }

    double power() { // ^ (right-associative)
        double base = primary()
        if (peek() != '^') return base
        take()
        nest(1)
        double e = unary()
        nest(-1)
        double r = Math.pow(base, e)
        if (Double.isNaN(r) || Double.isInfinite(r)) throw new CalcError('math')
        r
    }

    double primary() {
        String t = take()
        if (t == '(') {
            nest(1)
            double v = expr()
            if (take() != ')') throw new CalcError('syntax')
            nest(-1)
            return v
        }
        if (t ==~ /[0-9]+\.?[0-9]*|\.[0-9]+/) {
            double v = Double.parseDouble(t)
            if (Double.isInfinite(v)) throw new CalcError('math') // too big for a double
            return v
        }
        throw new CalcError('syntax')
    }
}

// same output as C printf("%.12g"): exact decimal value rounded half to even
String format12(double v) {
    if (v == 0d) return '0'
    BigDecimal d = new BigDecimal(v).round(new MathContext(12, RoundingMode.HALF_EVEN)).stripTrailingZeros()
    int e = d.precision() - d.scale() - 1
    if (e >= -4 && e < 12) return d.toPlainString()
    String digits = d.unscaledValue().abs().toString()
    String mant = (v < 0 ? '-' : '') + digits[0] + (digits.length() > 1 ? '.' + digits.substring(1) : '')
    mant + 'e' + (e < 0 ? '-' : '+') + (Math.abs(e) < 10 ? '0' : '') + Math.abs(e)
}

String evaluate(String text) {
    if (text.length() > MAX_LEN || !(text ==~ /[0-9+\-*\/%^(). \t]*/)) return 'Error: syntax'
    try {
        double v = new Parser(text).run()
        if (Double.isNaN(v) || Double.isInfinite(v)) throw new CalcError('math')
        format12(v)
    } catch (CalcError e) {
        'Error: ' + e.message
    }
}

def console = System.console()
boolean interactive = console != null && console.isTerminal() && !('--batch' in args)
if (interactive) print 'Calculator (Groovy). Type an expression, q to quit.\n> '
// Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
@Field reader = new BufferedReader(new InputStreamReader(System.in, 'ISO-8859-1'))
String readLine8859() {
    StringBuilder sb = new StringBuilder()
    int c = reader.read()
    if (c < 0) return null
    while (c >= 0 && c != 10) { sb.append((char) c); c = reader.read() }
    if (sb.length() > 0 && sb.charAt(sb.length() - 1) == (char) 13) sb.setLength(sb.length() - 1)
    sb.toString()
}
String line
while ((line = readLine8859()) != null) {
    String w = line.replaceAll('^[ \t]+|[ \t]+$', '')
    if (interactive && w in ['q', 'quit', 'exit']) break
    if (w) println evaluate(line)
    if (interactive) print '> '
    System.out.flush()
}
