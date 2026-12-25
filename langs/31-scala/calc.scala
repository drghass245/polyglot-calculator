// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import java.math.{BigDecimal, MathContext, RoundingMode}
import java.io.{BufferedReader, InputStreamReader}

val MaxLen = 1000   // longer lines are a syntax error
val MaxDepth = 100  // deeper nesting of ( unary-signs ^ is a syntax error

class CalcError(message: String) extends Exception(message)

class Parser(text: String):
  private val tokens = """[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]""".r.findAllIn(text).toVector
  private var pos = 0
  private var depth = 0

  private def nest(step: Int): Unit =
    depth += step
    if depth > MaxDepth then throw CalcError("syntax")

  private def peek: String = if pos < tokens.length then tokens(pos) else ""
  private def take(): String = { val t = peek; pos += 1; t }

  def run(): Double =
    val v = expr()
    if pos < tokens.length then throw CalcError("syntax")
    v

  private def expr(): Double = // + -
    var v = term()
    while peek == "+" || peek == "-" do
      v = if take() == "+" then v + term() else v - term()
    v

  private def term(): Double = // * / %
    var v = unary()
    while Set("*", "/", "%").contains(peek) do
      val op = take()
      val r = unary()
      v =
        if op == "*" then v * r
        else if r == 0 then throw CalcError("division by zero")
        else if op == "/" then v / r
        else v % r // Scala % on doubles has the sign of the dividend, like fmod
    v

  private def unary(): Double = // - +
    val sign = peek
    if sign != "-" && sign != "+" then return power()
    take()
    nest(1)
    val v = unary()
    nest(-1)
    if sign == "-" then -v else v

  private def power(): Double = // ^ (right-associative)
    val base = primary()
    if peek != "^" then return base
    take()
    nest(1)
    val exp = unary()
    nest(-1)
    val r = math.pow(base, exp)
    if r.isNaN || r.isInfinite then throw CalcError("math")
    r

  private def primary(): Double =
    val t = take()
    if t == "(" then
      nest(1)
      val v = expr()
      if take() != ")" then throw CalcError("syntax")
      nest(-1)
      v
    else if t.matches("""[0-9]+\.?[0-9]*|\.[0-9]+""") then
      val v = t.toDouble
      if v.isInfinite then throw CalcError("math") // too big for a double
      v
    else throw CalcError("syntax")

object Calc:
  // Same output as C printf("%.12g"): exact decimal value rounded half to even.
  def format(v: Double): String =
    if v == 0 then return "0"
    val d = BigDecimal(v).round(MathContext(12, RoundingMode.HALF_EVEN)).stripTrailingZeros()
    val exp = d.precision() - d.scale() - 1
    if exp >= -4 && exp < 12 then return d.toPlainString
    val digits = d.unscaledValue().abs().toString
    val mant = (if v < 0 then "-" else "") + digits.head + (if digits.length > 1 then "." + digits.tail else "")
    mant + "e" + (if exp < 0 then "-" else "+") + (if math.abs(exp) < 10 then "0" else "") + math.abs(exp)

  def evaluate(text: String): String =
    try
      if text.length > MaxLen || !text.matches("[0-9+\\-*/%^(). \t]*") then throw CalcError("syntax")
      val v = Parser(text).run()
      if v.isNaN || v.isInfinite then throw CalcError("math")
      format(v)
    catch case e: CalcError => "Error: " + e.getMessage

  // Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at \n only; one trailing \r is dropped.
  private val input = BufferedReader(InputStreamReader(System.in, "ISO-8859-1"))

  def readLine8859(): String | Null =
    val sb = StringBuilder()
    var c = input.read()
    if c < 0 then return null
    while c >= 0 && c != '\n' do
      sb.append(c.toChar)
      c = input.read()
    if sb.nonEmpty && sb.last == '\r' then sb.setLength(sb.length - 1)
    sb.toString

  def main(args: Array[String]): Unit =
    val console = System.console()
    val interactive = console != null && console.isTerminal && !args.contains("--batch")
    if interactive then print("Calculator (Scala). Type an expression, q to quit.\n> ")
    var line = readLine8859()
    while line != null do
      val w = line.replaceAll("^[ \t]+|[ \t]+$", "")
      if interactive && Set("q", "quit", "exit").contains(w) then line = null
      else
        if w.nonEmpty then println(evaluate(line))
        if interactive then print("> ")
        Console.flush()
        line = readLine8859()
