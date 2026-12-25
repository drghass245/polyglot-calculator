// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
package main

import (
	"bufio"
	"fmt"
	"math"
	"os"
	"regexp"
	"strconv"
	"strings"
)

var tokenRe = regexp.MustCompile(`\d+\.?\d*|\.\d+|\S`)
var numberRe = regexp.MustCompile(`^(\d+\.?\d*|\.\d+)$`)

type calcError string

const (
	maxLen   = 1000 // longer lines are a syntax error
	maxDepth = 100  // deeper nesting of ( unary-signs ^ is a syntax error
)

type parser struct {
	tokens []string
	pos    int
	depth  int
}

func (p *parser) nest(step int) {
	p.depth += step
	if p.depth > maxDepth {
		panic(calcError("syntax"))
	}
}

func (p *parser) peek() string {
	if p.pos < len(p.tokens) {
		return p.tokens[p.pos]
	}
	return ""
}

func (p *parser) take() string { t := p.peek(); p.pos++; return t }

func (p *parser) expr() float64 { // + -
	v := p.term()
	for p.peek() == "+" || p.peek() == "-" {
		if p.take() == "+" {
			v += p.term()
		} else {
			v -= p.term()
		}
	}
	return v
}

func (p *parser) term() float64 { // * / %
	v := p.unary()
	for op := p.peek(); op == "*" || op == "/" || op == "%"; op = p.peek() {
		p.take()
		r := p.unary()
		switch {
		case op == "*":
			v *= r
		case r == 0:
			panic(calcError("division by zero"))
		case op == "/":
			v /= r
		default:
			v = math.Mod(v, r)
		}
	}
	return v
}

func (p *parser) unary() float64 { // - +
	switch p.peek() {
	case "-", "+":
		sign := p.take()
		p.nest(1)
		v := p.unary()
		p.nest(-1)
		if sign == "-" {
			return -v
		}
		return v
	}
	return p.power()
}

func (p *parser) power() float64 { // ^ (right-associative)
	base := p.primary()
	if p.peek() != "^" {
		return base
	}
	p.take()
	p.nest(1)
	exp := p.unary()
	p.nest(-1)
	r := math.Pow(base, exp)
	if math.IsInf(r, 0) || math.IsNaN(r) {
		panic(calcError("math"))
	}
	return r
}

func (p *parser) primary() float64 {
	t := p.take()
	if t == "(" {
		p.nest(1)
		v := p.expr()
		if p.take() != ")" {
			panic(calcError("syntax"))
		}
		p.nest(-1)
		return v
	}
	if numberRe.MatchString(t) {
		v, _ := strconv.ParseFloat(t, 64)
		if math.IsInf(v, 0) { // too big for a double
			panic(calcError("math"))
		}
		return v
	}
	panic(calcError("syntax"))
}

func evaluate(text string) (out string) {
	if len(text) > maxLen || strings.Trim(text, "0123456789+-*/%^(). \t") != "" {
		return "Error: syntax"
	}
	defer func() {
		if e := recover(); e != nil {
			out = "Error: " + string(e.(calcError))
		}
	}()
	p := &parser{tokens: tokenRe.FindAllString(text, -1)}
	v := p.expr()
	if p.pos < len(p.tokens) {
		panic(calcError("syntax"))
	}
	if math.IsInf(v, 0) || math.IsNaN(v) {
		panic(calcError("math"))
	}
	return format(v + 0) // + 0 turns -0 into 0
}

// format gives the same output as C printf("%.12g").
func format(v float64) string {
	if v == 0 {
		return "0"
	}
	s := strconv.FormatFloat(v, 'e', 11, 64) // d.ddddddddddde±XX
	exp, _ := strconv.Atoi(s[strings.IndexByte(s, 'e')+1:])
	if exp < -4 || exp >= 12 {
		mant := strings.TrimRight(strings.TrimRight(s[:strings.IndexByte(s, 'e')], "0"), ".")
		sign := "+"
		if exp < 0 {
			sign, exp = "-", -exp
		}
		return fmt.Sprintf("%se%s%02d", mant, sign, exp)
	}
	s = strconv.FormatFloat(v, 'f', 11-exp, 64)
	if strings.Contains(s, ".") {
		s = strings.TrimRight(strings.TrimRight(s, "0"), ".")
	}
	return s
}

// readLine returns one line as bytes without the line ending. Lines longer than
// maxLen+1 bytes are read to the end but only their first maxLen+1 bytes are kept.
func readLine(in *bufio.Reader) (string, bool) {
	var line []byte
	got := false
	for {
		part, err := in.ReadSlice('\n')
		got = got || len(part) > 0
		if room := maxLen + 1 - len(line); room > 0 {
			line = append(line, part[:min(room, len(part))]...)
		}
		if err != bufio.ErrBufferFull {
			text := strings.TrimSuffix(strings.TrimSuffix(string(line), "\n"), "\r")
			return text, got
		}
	}
}

func batch() {
	in := bufio.NewReader(os.Stdin)
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	for {
		line, ok := readLine(in)
		if !ok {
			return
		}
		if strings.Trim(line, " \t") != "" {
			fmt.Fprintln(out, evaluate(line))
		}
	}
}

// ---------- terminal UI ----------

var buttons = [][]string{
	{"C", "(", ")", "<"},
	{"7", "8", "9", "/"},
	{"4", "5", "6", "*"},
	{"1", "2", "3", "-"},
	{"0", ".", "%", "+"},
	{"^", "="},
}

const width = 23

func fit(s string) string {
	if len(s) > width {
		s = s[len(s)-width:]
	}
	return fmt.Sprintf("%*s", width, s)
}

func draw(expr, result, lit string) {
	var b strings.Builder
	line := "+" + strings.Repeat("-", width) + "+\n"
	b.WriteString("\x1b[H\x1b[2J" + line + "|" + fit(expr) + "|\n|" + fit(result) + "|\n" + line)
	for _, row := range buttons {
		for i, label := range row {
			text := "[ " + label + " ]"
			if label == "=" {
				text = "[       =       ]"
			}
			if label == lit {
				text = "\x1b[7m" + text + "\x1b[0m"
			}
			if i > 0 {
				b.WriteString(" ")
			}
			b.WriteString(text)
		}
		b.WriteString("\n\n")
	}
	b.WriteString("Enter: =  Backspace: <  c: C  Esc: quit")
	os.Stdout.WriteString(strings.ReplaceAll(b.String(), "\n", "\r\n"))
}

func tui() {
	expr, result, lit := "", "", ""
	done := false // result of the last "=" is shown
	buf := make([]byte, 64)
	for {
		draw(expr, result, lit)
		n, err := os.Stdin.Read(buf)
		if err != nil {
			return
		}
		chunk := string(buf[:n])
		if chunk == "\x1b" || chunk == "\x03" {
			return
		}
		lit = ""
		if strings.HasPrefix(chunk, "\x1b") { // arrows, F-keys
			continue
		}
		for _, ch := range chunk {
			key := string(ch)
			switch key {
			case "\r", "\n":
				key = "="
			case "\x7f", "\b":
				key = "<"
			case "c":
				key = "C"
			}
			if !strings.Contains("C()<0123456789.+-*/%^=", key) {
				lit = ""
				continue
			}
			lit = key
			switch {
			case key == "C":
				expr, result, done = "", "", false
			case key == "=":
				if expr != "" {
					result, done = evaluate(expr), true
				}
			case done: // start a new expression; an operator continues from the result
				if strings.Contains("+-*/%^", key) && !strings.HasPrefix(result, "Error") {
					expr = result + key
				} else if key == "<" {
					expr = ""
				} else {
					expr = key
				}
				result, done = "", false
			case key == "<":
				if expr != "" {
					expr = expr[:len(expr)-1]
				}
			default:
				expr += key
			}
		}
	}
}

func main() {
	isBatch := !isTerminal()
	for _, a := range os.Args[1:] {
		if a == "--batch" {
			isBatch = true
		}
	}
	if isBatch {
		batch()
		return
	}
	restore := makeRaw()
	os.Stdout.WriteString("\x1b[?1049h\x1b[?25l") // alternate screen, hide cursor
	tui()
	os.Stdout.WriteString("\x1b[?25h\x1b[?1049l")
	restore()
}
