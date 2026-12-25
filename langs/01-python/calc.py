"""Basic calculator: terminal UI, or batch mode with --batch / piped stdin."""
import math
import os
import re
import sys

TOKEN = re.compile(r"[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]")
NUMBER = re.compile(r"[0-9]+\.?[0-9]*|\.[0-9]+")
ALLOWED = set("0123456789+-*/%^(). \t")
MAX_LEN = 1000   # longer lines are a syntax error
MAX_DEPTH = 100  # deeper nesting of ( unary-signs ^ is a syntax error


class CalcError(Exception):
    pass


def evaluate(text):
    """Return the formatted result of an expression or an 'Error: ...' string.
    text is a str with one character per input byte (batch mode decodes as Latin-1)."""
    if len(text) > MAX_LEN or not set(text) <= ALLOWED:
        return "Error: syntax"
    tokens = TOKEN.findall(text)
    pos = 0
    depth = 0

    def nest(step):
        nonlocal depth
        depth += step
        if depth > MAX_DEPTH:
            raise CalcError("syntax")

    def peek():
        return tokens[pos] if pos < len(tokens) else None

    def take():
        nonlocal pos
        pos += 1
        return tokens[pos - 1] if pos <= len(tokens) else None

    def expr():  # + -
        v = term()
        while peek() in ("+", "-"):
            v = v + term() if take() == "+" else v - term()
        return v

    def term():  # * / %
        v = unary()
        while peek() in ("*", "/", "%"):
            op, r = take(), unary()
            if op == "*":
                v *= r
            elif r == 0:
                raise CalcError("division by zero")
            else:
                v = v / r if op == "/" else math.fmod(v, r)
        return v

    def unary():  # - +
        if peek() in ("-", "+"):
            sign = take()
            nest(1)
            v = unary()
            nest(-1)
            return -v if sign == "-" else v
        return power()

    def power():  # ^ (right-associative)
        base = primary()
        if peek() == "^":
            take()
            nest(1)
            exp = unary()
            nest(-1)
            try:
                return math.pow(base, exp)
            except (ValueError, OverflowError):
                raise CalcError("math")
        return base

    def primary():
        t = take()
        if t == "(":
            nest(1)
            v = expr()
            if take() != ")":
                raise CalcError("syntax")
            nest(-1)
            return v
        if t is not None and NUMBER.fullmatch(t):
            v = float(t)
            if math.isinf(v):  # too big for a double
                raise CalcError("math")
            return v
        raise CalcError("syntax")

    try:
        v = expr()
        if peek() is not None:
            raise CalcError("syntax")
        if not math.isfinite(v):
            raise CalcError("math")
        return "%.12g" % (v + 0.0)  # + 0.0 turns -0 into 0
    except CalcError as e:
        return "Error: " + str(e)


def batch():
    for raw in sys.stdin.buffer:
        line = raw.rstrip(b"\n")
        if line.endswith(b"\r"):
            line = line[:-1]
        if line.strip(b" \t"):
            print(evaluate(line.decode("latin-1")), flush=True)


BUTTONS = [
    ["C", "(", ")", "<"],
    ["7", "8", "9", "/"],
    ["4", "5", "6", "*"],
    ["1", "2", "3", "-"],
    ["0", ".", "%", "+"],
    ["^", "="],
]
WIDTH = 23  # display width inside the frame


def read_key():
    """Return one key: a character, 'ENTER', 'BACK', 'ESC', or '' for ignored keys."""
    if os.name == "nt":
        import msvcrt
        ch = msvcrt.getwch()
        if ch in ("\x00", "\xe0"):  # arrows, F-keys: skip second byte
            msvcrt.getwch()
            return ""
    else:
        import select
        ch = os.read(0, 1).decode(errors="ignore")  # unbuffered, so select() sees the rest
        if ch == "\x1b":  # lone Esc, or start of an arrow/F-key sequence
            if not select.select([0], [], [], 0.03)[0]:
                return "ESC"
            while select.select([0], [], [], 0.01)[0]:
                os.read(0, 1)
            return ""
    if ch == "\x1b" or ch == "\x03":
        return "ESC"
    if ch in ("\r", "\n"):
        return "ENTER"
    if ch in ("\x08", "\x7f"):
        return "BACK"
    return ch


def draw(expr, result, lit):
    out = ["\x1b[H\x1b[2J", "+" + "-" * WIDTH + "+\n"]
    out.append("|" + expr[-WIDTH:].rjust(WIDTH) + "|\n")
    out.append("|" + result[-WIDTH:].rjust(WIDTH) + "|\n")
    out.append("+" + "-" * WIDTH + "+\n")
    for row in BUTTONS:
        cells = []
        for label in row:
            text = "[" + label.center(15 if label == "=" else 3) + "]"
            cells.append("\x1b[7m" + text + "\x1b[0m" if label == lit else text)
        out.append(" ".join(cells) + "\n\n")
    out.append("Enter: =  Backspace: <  c: C  Esc: quit")
    sys.stdout.write("".join(out).replace("\n", "\r\n"))
    sys.stdout.flush()


def tui():
    expr, result, done = "", "", False  # done: result of the last "=" is shown
    lit = ""
    while True:
        draw(expr, result, lit)
        key = read_key()
        if key == "ESC":
            return
        key = {"ENTER": "=", "BACK": "<", "c": "C"}.get(key, key)
        if key not in "C()<0123456789.+-*/%^=" or not key:
            lit = ""
            continue
        lit = key
        if key == "C":
            expr, result, done = "", "", False
        elif key == "=":
            if expr:
                result, done = evaluate(expr), True
        elif done:  # start a new expression; an operator continues from the result
            ok = not result.startswith("Error")
            expr = (result + key) if key in "+-*/%^" and ok else ("" if key == "<" else key)
            result, done = "", False
        elif key == "<":
            expr = expr[:-1]
        else:
            expr += key


def main():
    if "--batch" in sys.argv or not sys.stdin.isatty():
        batch()
        return
    if os.name == "nt":
        os.system("")  # enables ANSI escape codes in the Windows console
        restore = None
    else:
        import termios
        import tty
        restore = termios.tcgetattr(sys.stdin)
        tty.setraw(sys.stdin)
    sys.stdout.write("\x1b[?1049h\x1b[?25l")  # alternate screen, hide cursor
    try:
        tui()
    finally:
        sys.stdout.write("\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()
        if restore:
            import termios
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, restore)


if __name__ == "__main__":
    main()
