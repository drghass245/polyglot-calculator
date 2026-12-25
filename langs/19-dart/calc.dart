// Basic calculator: REPL, or batch mode with --batch / piped stdin.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

class CalcError implements Exception {
  final String message;
  CalcError(this.message);
}

const maxLen = 1000; // longer lines are a syntax error
const maxDepth = 100; // deeper nesting of ( unary-signs ^ is a syntax error
const allowed = '0123456789+-*/%^(). \t';

class Parser {
  final List<String> tokens;
  int pos = 0;
  int depth = 0;

  void nest(int step) {
    depth += step;
    if (depth > maxDepth) throw CalcError('syntax');
  }

  Parser(String text)
      : tokens = RegExp(r'[0-9]+\.?[0-9]*|\.[0-9]+|\S').allMatches(text).map((m) => m.group(0)!).toList();

  String peek() => pos < tokens.length ? tokens[pos] : '';
  String take() {
    final t = peek();
    pos++;
    return t;
  }

  double expr() { // + -
    var v = term();
    while (peek() == '+' || peek() == '-') {
      v = take() == '+' ? v + term() : v - term();
    }
    return v;
  }

  double term() { // * / %
    var v = unary();
    while (peek() == '*' || peek() == '/' || peek() == '%') {
      final op = take();
      final r = unary();
      if (op == '*') {
        v *= r;
      } else if (r == 0) {
        throw CalcError('division by zero');
      } else if (op == '/') {
        v /= r;
      } else {
        v = v.remainder(r); // sign of the dividend, like C fmod
      }
    }
    return v;
  }

  double unary() { // - +
    if (peek() == '-' || peek() == '+') {
      final sign = take();
      nest(1);
      final v = unary();
      nest(-1);
      return sign == '-' ? -v : v;
    }
    return power();
  }

  double power() { // ^ (right-associative)
    final base = primary();
    if (peek() != '^') return base;
    take();
    nest(1);
    final exp = unary();
    nest(-1);
    final r = math.pow(base, exp).toDouble();
    if (!r.isFinite) throw CalcError('math');
    return r;
  }

  double primary() {
    final t = take();
    if (t == '(') {
      nest(1);
      final v = expr();
      if (take() != ')') throw CalcError('syntax');
      nest(-1);
      return v;
    }
    if (RegExp(r'^([0-9]+\.?[0-9]*|\.[0-9]+)$').hasMatch(t)) {
      final v = double.parse(t.endsWith('.') ? '${t}0' : t);
      if (v.isInfinite) throw CalcError('math'); // too big for a double
      return v;
    }
    throw CalcError('syntax');
  }
}

// text has one character per input byte (the input is read as Latin-1).
String evaluate(String text) {
  if (text.length > maxLen || text.split('').any((c) => !allowed.contains(c))) return 'Error: syntax';
  try {
    final p = Parser(text);
    final v = p.expr();
    if (p.pos < p.tokens.length) throw CalcError('syntax');
    if (!v.isFinite) throw CalcError('math');
    return format(v);
  } on CalcError catch (e) {
    return 'Error: ${e.message}';
  }
}

// Same output as C printf("%.12g"): exact decimal value of the double, rounded half to even.
String format(double v) {
  if (v == 0) return '0';
  final bits = (ByteData(8)..setFloat64(0, v.abs())).getUint64(0);
  final biased = (bits >> 52) & 0x7FF;
  var mant = BigInt.from(bits & 0xFFFFFFFFFFFFF);
  var e2 = biased - 1075; // value = mant * 2^e2
  if (biased != 0) mant += BigInt.one << 52; else e2 = -1074;
  var digits = e2 >= 0 ? (mant << e2).toString() : (mant * BigInt.from(5).pow(-e2)).toString();
  var exp = digits.length - 1 + (e2 < 0 ? e2 : 0);
  if (digits.length > 12) { // round to 12 significant digits, ties to even
    final head = BigInt.parse(digits.substring(0, 12));
    final rest = digits.substring(12);
    final half = '5'.padRight(rest.length, '0');
    final cmp = rest.compareTo(half);
    final up = cmp > 0 || (cmp == 0 && head.isOdd);
    digits = (up ? head + BigInt.one : head).toString();
    if (digits.length > 12) { digits = digits.substring(0, 12); exp++; }
  }
  digits = digits.replaceFirst(RegExp(r'0+$'), '');
  if (digits.isEmpty) digits = '0';
  final sign = v < 0 ? '-' : '';
  if (exp < -4 || exp >= 12) {
    final n = exp.abs();
    final mantissa = digits.length > 1 ? '${digits[0]}.${digits.substring(1)}' : digits;
    return '$sign${mantissa}e${exp < 0 ? '-' : '+'}${n < 10 ? '0' : ''}$n';
  }
  if (exp < 0) return '${sign}0.${'0' * (-exp - 1)}$digits';
  if (digits.length <= exp + 1) return '$sign$digits${'0' * (exp + 1 - digits.length)}';
  return '$sign${digits.substring(0, exp + 1)}.${digits.substring(exp + 1)}';
}

void main(List<String> args) {
  final interactive = stdin.hasTerminal && !args.contains('--batch');
  if (interactive) stdout.write('Calculator (Dart). Type an expression, q to quit.\n> ');
  while (true) {
    final line = stdin.readLineSync(encoding: latin1); // bytes, never fails on invalid UTF-8
    if (line == null) break;
    final w = line.replaceAll(RegExp(r'^[ \t]+|[ \t]+$'), '');
    if (interactive && const ['q', 'quit', 'exit'].contains(w)) break;
    if (w.isNotEmpty) stdout.writeln(evaluate(line));
    if (interactive) stdout.write('> ');
  }
}
