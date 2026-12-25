// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import kotlin.math.abs
import kotlin.math.pow

const val MAX_LEN = 1000   // longer lines are a syntax error
const val MAX_DEPTH = 100  // deeper nesting of ( unary-signs ^ is a syntax error
val ALLOWED = Regex("[0-9+\\-*/%^(). \t]*")

class CalcError(message: String) : Exception(message)

class Parser(text: String) {
    private val tokens = Regex("""[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]""").findAll(text).map { it.value }.toList()
    private var pos = 0
    private var depth = 0

    private fun nest(step: Int) {
        depth += step
        if (depth > MAX_DEPTH) throw CalcError("syntax")
    }

    private fun peek() = tokens.getOrElse(pos) { "" }
    private fun take() = peek().also { pos++ }

    fun run(): Double {
        val v = expr()
        if (pos < tokens.size) throw CalcError("syntax")
        return v
    }

    private fun expr(): Double { // + -
        var v = term()
        while (peek() == "+" || peek() == "-") v = if (take() == "+") v + term() else v - term()
        return v
    }

    private fun term(): Double { // * / %
        var v = unary()
        while (peek() in setOf("*", "/", "%")) {
            val op = take()
            val r = unary()
            v = when {
                op == "*" -> v * r
                r == 0.0 -> throw CalcError("division by zero")
                op == "/" -> v / r
                else -> v % r // Kotlin % on doubles has the sign of the dividend, like fmod
            }
        }
        return v
    }

    private fun unary(): Double { // - +
        val sign = peek()
        if (sign != "-" && sign != "+") return power()
        take()
        nest(1)
        val v = unary()
        nest(-1)
        return if (sign == "-") -v else v
    }

    private fun power(): Double { // ^ (right-associative)
        val base = primary()
        if (peek() != "^") return base
        take()
        nest(1)
        val exp = unary()
        nest(-1)
        val r = base.pow(exp)
        if (!r.isFinite()) throw CalcError("math")
        return r
    }

    private fun primary(): Double {
        val t = take()
        if (t == "(") {
            nest(1)
            val v = expr()
            if (take() != ")") throw CalcError("syntax")
            nest(-1)
            return v
        }
        if (Regex("""[0-9]+\.?[0-9]*|\.[0-9]+""").matches(t)) {
            val v = t.toDouble()
            if (v.isInfinite()) throw CalcError("math") // too big for a double
            return v
        }
        throw CalcError("syntax")
    }
}

// Same output as C printf("%.12g"): exact decimal value rounded half to even.
fun format(v: Double): String {
    if (v == 0.0) return "0"
    val d = BigDecimal(v).round(MathContext(12, RoundingMode.HALF_EVEN)).stripTrailingZeros()
    val exp = d.precision() - d.scale() - 1
    if (exp in -4..11) return d.toPlainString()
    val digits = d.unscaledValue().abs().toString()
    val mant = (if (v < 0) "-" else "") + digits[0] + (if (digits.length > 1) "." + digits.substring(1) else "")
    return mant + "e" + (if (exp < 0) "-" else "+") + (if (abs(exp) < 10) "0" else "") + abs(exp)
}

fun evaluate(text: String): String = try {
    if (text.length > MAX_LEN || !ALLOWED.matches(text)) throw CalcError("syntax")
    val v = Parser(text).run()
    if (!v.isFinite()) throw CalcError("math")
    format(v)
} catch (e: CalcError) {
    "Error: ${e.message}"
}

// Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
val input = System.`in`.bufferedReader(Charsets.ISO_8859_1)

fun readLine8859(): String? {
    val sb = StringBuilder()
    var c = input.read()
    if (c < 0) return null
    while (c >= 0 && c != '\n'.code) { sb.append(c.toChar()); c = input.read() }
    if (sb.endsWith("\r")) sb.setLength(sb.length - 1)
    return sb.toString()
}

fun main(args: Array<String>) {
    val interactive = System.console()?.isTerminal == true && "--batch" !in args
    if (interactive) print("Calculator (Kotlin). Type an expression, q to quit.\n> ")
    while (true) {
        val line = readLine8859() ?: break
        val w = line.trim(' ', '\t')
        if (interactive && w in setOf("q", "quit", "exit")) break
        if (w.isNotEmpty()) println(evaluate(line))
        if (interactive) print("> ")
        System.out.flush()
    }
}
