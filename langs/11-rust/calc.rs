// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
use std::io::{self, BufRead, IsTerminal, Read, Write};

// ---------- parser ----------

type Res = Result<f64, &'static str>;

fn tokenize(text: &str) -> Vec<String> {
    let c: Vec<char> = text.chars().collect();
    let digit = |i: usize| i < c.len() && c[i].is_ascii_digit();
    let (mut tokens, mut i) = (Vec::new(), 0);
    while i < c.len() {
        let start = i;
        if c[i].is_whitespace() {
            i += 1;
            continue;
        } else if digit(i) {
            while digit(i) { i += 1; }
            if i < c.len() && c[i] == '.' { i += 1; }
            while digit(i) { i += 1; }
        } else if c[i] == '.' && digit(i + 1) {
            i += 1;
            while digit(i) { i += 1; }
        } else {
            i += 1;
        }
        tokens.push(c[start..i].iter().collect());
    }
    tokens
}

const MAX_LEN: usize = 1000; // longer lines are a syntax error
const MAX_DEPTH: u32 = 100; // deeper nesting of ( unary-signs ^ is a syntax error

struct Parser { tokens: Vec<String>, pos: usize, depth: u32 }

impl Parser {
    fn nest(&mut self, step: i32) -> Result<(), &'static str> {
        self.depth = self.depth.wrapping_add_signed(step);
        if self.depth > MAX_DEPTH { Err("syntax") } else { Ok(()) }
    }
    fn peek(&self) -> &str { self.tokens.get(self.pos).map_or("", |s| s.as_str()) }
    fn take(&mut self) -> String { self.pos += 1; self.tokens.get(self.pos - 1).cloned().unwrap_or_default() }

    fn expr(&mut self) -> Res { // + -
        let mut v = self.term()?;
        while matches!(self.peek(), "+" | "-") {
            if self.take() == "+" { v += self.term()?; } else { v -= self.term()?; }
        }
        Ok(v)
    }
    fn term(&mut self) -> Res { // * / %
        let mut v = self.unary()?;
        while matches!(self.peek(), "*" | "/" | "%") {
            let op = self.take();
            let r = self.unary()?;
            if op == "*" { v *= r; }
            else if r == 0.0 { return Err("division by zero"); }
            else if op == "/" { v /= r; }
            else { v %= r; } // Rust % on floats has the sign of the dividend, like fmod
        }
        Ok(v)
    }
    fn unary(&mut self) -> Res { // - +
        match self.peek() {
            "-" | "+" => {
                let sign = self.take();
                self.nest(1)?;
                let v = self.unary()?;
                self.nest(-1)?;
                Ok(if sign == "-" { -v } else { v })
            }
            _ => self.power(),
        }
    }
    fn power(&mut self) -> Res { // ^ (right-associative)
        let base = self.primary()?;
        if self.peek() != "^" { return Ok(base); }
        self.take();
        self.nest(1)?;
        let exp = self.unary()?;
        self.nest(-1)?;
        let r = base.powf(exp);
        if r.is_finite() { Ok(r) } else { Err("math") }
    }
    fn primary(&mut self) -> Res {
        let t = self.take();
        if t == "(" {
            self.nest(1)?;
            let v = self.expr()?;
            if self.take() != ")" { return Err("syntax"); }
            self.nest(-1)?;
            return Ok(v);
        }
        if t.starts_with(|ch: char| ch.is_ascii_digit() || ch == '.') && t != "." {
            let v: f64 = t.parse().map_err(|_| "syntax")?;
            return if v.is_infinite() { Err("math") } else { Ok(v) }; // too big for a double
        }
        Err("syntax")
    }
}

fn evaluate(text: &str) -> String {
    if text.len() > MAX_LEN || !text.chars().all(|c| "0123456789+-*/%^(). \t".contains(c)) {
        return "Error: syntax".into();
    }
    let mut p = Parser { tokens: tokenize(text), pos: 0, depth: 0 };
    let result = p.expr().and_then(|v| {
        if p.pos < p.tokens.len() { Err("syntax") }
        else if !v.is_finite() { Err("math") }
        else { Ok(v + 0.0) } // + 0.0 turns -0 into 0
    });
    match result {
        Ok(v) => format(v),
        Err(e) => format!("Error: {}", e),
    }
}

/// Same output as C printf("%.12g").
fn format(v: f64) -> String {
    if v == 0.0 { return "0".into(); }
    let s = format!("{:.11e}", v); // d.ddddddddddde<exp>
    let (mant, exp) = s.split_once('e').unwrap();
    let exp: i32 = exp.parse().unwrap();
    if exp < -4 || exp >= 12 {
        let mant = mant.trim_end_matches('0').trim_end_matches('.');
        return format!("{}e{}{:02}", mant, if exp < 0 { '-' } else { '+' }, exp.abs());
    }
    let s = format!("{:.*}", (11 - exp) as usize, v);
    if s.contains('.') { s.trim_end_matches('0').trim_end_matches('.').into() } else { s }
}

fn batch() {
    let out = io::stdout();
    let mut out = out.lock();
    // Read lines as bytes; invalid UTF-8 becomes U+FFFD, which evaluate() rejects.
    for raw in io::stdin().lock().split(b'\n').map_while(Result::ok) {
        let raw = raw.strip_suffix(b"\r").unwrap_or(&raw);
        let line = String::from_utf8_lossy(raw);
        if !line.trim_matches(|c| c == ' ' || c == '\t').is_empty() {
            writeln!(out, "{}", evaluate(&line)).unwrap();
        }
    }
}

// ---------- raw keyboard mode via OS calls ----------

#[cfg(unix)]
mod term {
    extern "C" {
        fn tcgetattr(fd: i32, t: *mut u32) -> i32;
        fn tcsetattr(fd: i32, action: i32, t: *const u32) -> i32;
    }
    const LFLAG: usize = 3; // index of c_lflag in struct termios
    const ISIG: u32 = 0o1;
    const ICANON: u32 = 0o2;
    const ECHO: u32 = 0o10;
    pub struct Saved([u32; 16]);

    pub fn make_raw() -> Saved {
        let mut t = [0u32; 16];
        unsafe { tcgetattr(0, t.as_mut_ptr()) };
        let saved = Saved(t);
        t[LFLAG] &= !(ICANON | ECHO | ISIG);
        unsafe { tcsetattr(0, 0, t.as_ptr()) };
        saved
    }
    pub fn restore(s: Saved) { unsafe { tcsetattr(0, 0, s.0.as_ptr()) }; }
}

#[cfg(windows)]
mod term {
    use std::ffi::c_void;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetStdHandle(id: u32) -> *mut c_void;
        fn GetConsoleMode(h: *mut c_void, mode: *mut u32) -> i32;
        fn SetConsoleMode(h: *mut c_void, mode: u32) -> i32;
    }
    const STD_INPUT: u32 = -10i32 as u32;
    const STD_OUTPUT: u32 = -11i32 as u32;
    pub struct Saved(u32, u32);

    pub fn make_raw() -> Saved {
        unsafe {
            let (i, o) = (GetStdHandle(STD_INPUT), GetStdHandle(STD_OUTPUT));
            let (mut im, mut om) = (0, 0);
            GetConsoleMode(i, &mut im);
            GetConsoleMode(o, &mut om);
            SetConsoleMode(i, 0x0200); // virtual terminal input only: no line input, echo, Ctrl+C
            SetConsoleMode(o, om | 0x0004); // ANSI escape codes
            Saved(im, om)
        }
    }
    pub fn restore(s: Saved) {
        unsafe {
            SetConsoleMode(GetStdHandle(STD_INPUT), s.0);
            SetConsoleMode(GetStdHandle(STD_OUTPUT), s.1);
        }
    }
}

// ---------- terminal UI ----------

const BUTTONS: [&[&str]; 6] = [
    &["C", "(", ")", "<"], &["7", "8", "9", "/"], &["4", "5", "6", "*"],
    &["1", "2", "3", "-"], &["0", ".", "%", "+"], &["^", "="],
];
const WIDTH: usize = 23;

fn fit(s: &str) -> String {
    let tail = if s.len() > WIDTH { &s[s.len() - WIDTH..] } else { s };
    format!("{:>w$}", tail, w = WIDTH)
}

fn draw(expr: &str, result: &str, lit: &str) {
    let line = format!("+{}+\n", "-".repeat(WIDTH));
    let mut out = format!("\x1b[H\x1b[2J{}|{}|\n|{}|\n{}", line, fit(expr), fit(result), line);
    for row in BUTTONS {
        let cells: Vec<String> = row.iter().map(|&b| {
            let text = if b == "=" { "[       =       ]".to_string() } else { format!("[ {} ]", b) };
            if b == lit { format!("\x1b[7m{}\x1b[0m", text) } else { text }
        }).collect();
        out += &(cells.join(" ") + "\n\n");
    }
    out += "Enter: =  Backspace: <  c: C  Esc: quit";
    let mut o = io::stdout();
    o.write_all(out.replace('\n', "\r\n").as_bytes()).unwrap();
    o.flush().unwrap();
}

fn tui() {
    let (mut expr, mut result, mut lit) = (String::new(), String::new(), String::new());
    let mut done = false; // result of the last "=" is shown
    let mut buf = [0u8; 64];
    loop {
        draw(&expr, &result, &lit);
        let n = match io::stdin().read(&mut buf) { Ok(n) if n > 0 => n, _ => return };
        let chunk = String::from_utf8_lossy(&buf[..n]).to_string();
        if chunk == "\x1b" || chunk == "\x03" { return; }
        lit.clear();
        if chunk.starts_with('\x1b') { continue; } // arrows, F-keys
        for ch in chunk.chars() {
            let key = match ch { '\r' | '\n' => '=', '\x7f' | '\x08' => '<', 'c' => 'C', other => other };
            if !"C()<0123456789.+-*/%^=".contains(key) { lit.clear(); continue; }
            lit = key.to_string();
            if key == 'C' {
                expr.clear(); result.clear(); done = false;
            } else if key == '=' {
                if !expr.is_empty() { result = evaluate(&expr); done = true; }
            } else if done { // start a new expression; an operator continues from the result
                expr = if "+-*/%^".contains(key) && !result.starts_with("Error") { format!("{}{}", result, key) }
                       else if key == '<' { String::new() } else { key.to_string() };
                result.clear();
                done = false;
            } else if key == '<' {
                expr.pop();
            } else {
                expr.push(key);
            }
        }
    }
}

fn main() {
    if std::env::args().any(|a| a == "--batch") || !io::stdin().is_terminal() {
        return batch();
    }
    let saved = term::make_raw();
    print!("\x1b[?1049h\x1b[?25l"); // alternate screen, hide cursor
    tui();
    print!("\x1b[?25h\x1b[?1049l");
    io::stdout().flush().unwrap();
    term::restore(saved);
}
