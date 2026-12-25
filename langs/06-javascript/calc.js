// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
"use strict";

class CalcError extends Error {}

const MAX_LEN = 1000;  // longer lines are a syntax error
const MAX_DEPTH = 100; // deeper nesting of ( unary-signs ^ is a syntax error

// text has one character per input byte (batch mode decodes as Latin-1).
function evaluate(text) {
  if (text.length > MAX_LEN || !/^[0-9+\-*\/%^(). \t]*$/.test(text)) return "Error: syntax";
  const tokens = text.match(/[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/g) || [];
  let pos = 0;
  let depth = 0;
  const nest = (step) => { depth += step; if (depth > MAX_DEPTH) throw new CalcError("syntax"); };
  const peek = () => tokens[pos];
  const take = () => tokens[pos++];

  function expr() { // + -
    let v = term();
    while (peek() === "+" || peek() === "-") v = take() === "+" ? v + term() : v - term();
    return v;
  }
  function term() { // * / %
    let v = unary();
    while (peek() === "*" || peek() === "/" || peek() === "%") {
      const op = take(), r = unary();
      if (op === "*") v *= r;
      else if (r === 0) throw new CalcError("division by zero");
      else v = op === "/" ? v / r : v % r; // JS % has the sign of the dividend, like fmod
    }
    return v;
  }
  function unary() { // - +
    if (peek() === "-" || peek() === "+") {
      const sign = take();
      nest(1);
      const v = unary();
      nest(-1);
      return sign === "-" ? -v : v;
    }
    return power();
  }
  function power() { // ^ (right-associative)
    const base = primary();
    if (peek() !== "^") return base;
    take();
    nest(1);
    const exp = unary();
    nest(-1);
    const r = Math.pow(base, exp);
    if (!isFinite(r)) throw new CalcError("math");
    return r;
  }
  function primary() {
    const t = take();
    if (t === "(") {
      nest(1);
      const v = expr();
      if (take() !== ")") throw new CalcError("syntax");
      nest(-1);
      return v;
    }
    if (t !== undefined && /^([0-9]+\.?[0-9]*|\.[0-9]+)$/.test(t)) {
      const v = parseFloat(t);
      if (!isFinite(v)) throw new CalcError("math"); // too big for a double
      return v;
    }
    throw new CalcError("syntax");
  }

  try {
    const v = expr();
    if (peek() !== undefined) throw new CalcError("syntax");
    if (!isFinite(v)) throw new CalcError("math");
    return format(v);
  } catch (e) {
    if (e instanceof CalcError) return "Error: " + e.message;
    throw e;
  }
}

// Same output as C printf("%.12g"): exact decimal value of the double, rounded half to even
// (toExponential/toFixed round ties up, printf rounds them to even).
function format(v) {
  if (v === 0) return "0";
  const view = new DataView(new ArrayBuffer(8));
  view.setFloat64(0, Math.abs(v));
  const bits = view.getBigUint64(0);
  const biased = Number(bits >> 52n);
  let mant = bits & ((1n << 52n) - 1n);
  let e2 = biased - 1075; // value = mant * 2^e2
  if (biased) mant |= 1n << 52n; else e2 = -1074;
  // exact decimal digits and the decimal exponent of the first digit
  let digits = e2 >= 0 ? (mant << BigInt(e2)).toString() : (mant * 5n ** BigInt(-e2)).toString();
  let exp = digits.length - 1 + Math.min(e2, 0);
  if (digits.length > 12) { // round to 12 significant digits, ties to even
    const head = BigInt(digits.slice(0, 12)), rest = digits.slice(12);
    const half = "5" + "0".repeat(rest.length - 1);
    const up = rest > half || (rest === half && head % 2n === 1n);
    digits = (head + (up ? 1n : 0n)).toString();
    if (digits.length > 12) { digits = digits.slice(0, 12); exp++; } // 999.. rounded up to 1000..
  }
  digits = digits.replace(/0+$/, "") || "0";
  const sign = v < 0 ? "-" : "";
  if (exp < -4 || exp >= 12) {
    const n = Math.abs(exp);
    const mantissa = digits[0] + (digits.length > 1 ? "." + digits.slice(1) : "");
    return sign + mantissa + "e" + (exp < 0 ? "-" : "+") + (n < 10 ? "0" : "") + n;
  }
  if (exp < 0) return sign + "0." + "0".repeat(-exp - 1) + digits;
  if (digits.length <= exp + 1) return sign + digits + "0".repeat(exp + 1 - digits.length);
  return sign + digits.slice(0, exp + 1) + "." + digits.slice(exp + 1);
}

function batch() {
  let data = "";
  process.stdin.setEncoding("latin1"); // one character per byte
  process.stdin.on("data", (chunk) => (data += chunk));
  process.stdin.on("end", () => {
    const out = [];
    for (let line of data.split("\n")) {
      if (line.endsWith("\r")) line = line.slice(0, -1);
      if (line.replace(/[ \t]/g, "")) out.push(evaluate(line));
    }
    process.stdout.write(out.map((l) => l + "\n").join(""));
  });
}

// ---------- terminal UI ----------

const BUTTONS = [
  ["C", "(", ")", "<"],
  ["7", "8", "9", "/"],
  ["4", "5", "6", "*"],
  ["1", "2", "3", "-"],
  ["0", ".", "%", "+"],
  ["^", "="],
];
const WIDTH = 23;

function draw(expr, result, lit) {
  const fit = (s) => s.slice(-WIDTH).padStart(WIDTH);
  let out = "\x1b[H\x1b[2J+" + "-".repeat(WIDTH) + "+\n";
  out += "|" + fit(expr) + "|\n|" + fit(result) + "|\n+" + "-".repeat(WIDTH) + "+\n";
  for (const row of BUTTONS) {
    out += row
      .map((b) => {
        const text = "[" + (b === "=" ? "       =       " : " " + b + " ") + "]";
        return b === lit ? "\x1b[7m" + text + "\x1b[0m" : text;
      })
      .join(" ") + "\n\n";
  }
  out += "Enter: =  Backspace: <  c: C  Esc: quit";
  process.stdout.write(out.replace(/\n/g, "\r\n"));
}

function tui() {
  let expr = "", result = "", lit = "", done = false; // done: result of the last "=" is shown

  function press(key) {
    lit = key;
    if (key === "C") {
      expr = result = "";
      done = false;
    } else if (key === "=") {
      if (expr) { result = evaluate(expr); done = true; }
    } else if (done) { // start a new expression; an operator continues from the result
      if ("+-*/%^".includes(key) && !result.startsWith("Error")) expr = result + key;
      else expr = key === "<" ? "" : key;
      result = "";
      done = false;
    } else if (key === "<") {
      expr = expr.slice(0, -1);
    } else {
      expr += key;
    }
  }

  function quit() {
    process.stdout.write("\x1b[?25h\x1b[?1049l");
    process.stdin.setRawMode(false);
    process.exit(0);
  }

  process.stdout.write("\x1b[?1049h\x1b[?25l"); // alternate screen, hide cursor
  process.stdin.setRawMode(true);
  process.stdin.setEncoding("utf8");
  process.stdin.on("data", (chunk) => {
    if (chunk === "\x1b" || chunk === "\x03") return quit();
    if (chunk.startsWith("\x1b")) { lit = ""; return draw(expr, result, lit); } // arrows, F-keys
    for (let ch of chunk) {
      ch = { "\r": "=", "\n": "=", "\x7f": "<", "\b": "<", c: "C" }[ch] || ch;
      if ("C()<0123456789.+-*/%^=".includes(ch)) press(ch);
      else lit = "";
    }
    draw(expr, result, lit);
  });
  draw(expr, result, lit);
}

if (process.argv.includes("--batch") || !process.stdin.isTTY) batch();
else tui();
