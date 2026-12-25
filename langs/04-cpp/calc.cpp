// Basic calculator: terminal UI, or batch mode with --batch / piped stdin.
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

#ifdef _WIN32
#include <conio.h>
#include <io.h>
#include <windows.h>
#define isatty _isatty
#else
#include <sys/select.h>
#include <termios.h>
#include <unistd.h>
#endif

// ---------- parser ----------

struct CalcError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

const size_t MAX_LEN = 1000;  // longer lines are a syntax error
const int MAX_DEPTH = 100;    // deeper nesting is a syntax error

class Parser {
    const std::string &s;
    size_t i = 0;
    int depth = 0;  // open ( + unary signs + pending ^

    void nest(int step) {
        depth += step;
        if (depth > MAX_DEPTH) throw CalcError("syntax");
    }

    char peek() {
        while (i < s.size() && std::isspace((unsigned char)s[i])) i++;
        return i < s.size() ? s[i] : '\0';
    }
    bool digit(size_t k) const { return k < s.size() && std::isdigit((unsigned char)s[k]); }

    double primary() {
        char c = peek();
        if (c == '(') {
            i++;
            nest(1);
            double v = expr();
            if (peek() != ')') throw CalcError("syntax");
            i++;
            nest(-1);
            return v;
        }
        if (digit(i) || (c == '.' && digit(i + 1))) {
            size_t start = i;
            while (digit(i)) i++;
            if (i < s.size() && s[i] == '.') i++;
            while (digit(i)) i++;
            double v = std::strtod(s.substr(start, i - start).c_str(), nullptr);
            if (std::isinf(v)) throw CalcError("math");  // too big for a double
            return v;
        }
        throw CalcError("syntax");
    }
    double power() {  // ^ is right-associative
        double b = primary();
        if (peek() != '^') return b;
        i++;
        nest(1);
        double r = std::pow(b, unary());
        nest(-1);
        if (!std::isfinite(r)) throw CalcError("math");
        return r;
    }
    double unary() {
        char c = peek();
        if (c != '-' && c != '+') return power();
        i++;
        nest(1);
        double v = unary();
        nest(-1);
        return c == '-' ? -v : v;
    }
    double term() {
        double v = unary();
        for (char c = peek(); c == '*' || c == '/' || c == '%'; c = peek()) {
            i++;
            double r = unary();
            if (c == '*') v *= r;
            else if (r == 0) throw CalcError("division by zero");
            else v = c == '/' ? v / r : std::fmod(v, r);
        }
        return v;
    }

public:
    explicit Parser(const std::string &text) : s(text) {}
    double expr() {
        double v = term();
        for (char c = peek(); c == '+' || c == '-'; c = peek()) {
            i++;
            v = c == '+' ? v + term() : v - term();
        }
        return v;
    }
    bool at_end() { return peek() == '\0'; }
};

std::string evaluate(const std::string &text) {
    if (text.size() > MAX_LEN || text.find_first_not_of("0123456789+-*/%^(). \t") != std::string::npos)
        return "Error: syntax";
    try {
        Parser p(text);
        double v = p.expr();
        if (!p.at_end()) throw CalcError("syntax");
        if (!std::isfinite(v)) throw CalcError("math");
        char buf[64];
        std::snprintf(buf, sizeof buf, "%.12g", v + 0.0);  // + 0.0 turns -0 into 0
        return buf;
    } catch (const CalcError &e) {
        return std::string("Error: ") + e.what();
    }
}

void batch() {
    std::string line;
    while (std::getline(std::cin, line)) {  // reads bytes, NUL included
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.find_first_not_of(" \t") == std::string::npos) continue;
        std::cout << evaluate(line) << std::endl;
    }
}

// ---------- terminal UI ----------

const std::vector<std::vector<std::string>> BUTTONS = {
    {"C", "(", ")", "<"}, {"7", "8", "9", "/"}, {"4", "5", "6", "*"},
    {"1", "2", "3", "-"}, {"0", ".", "%", "+"}, {"^", "="},
};
const size_t WIDTH = 23;
const int K_NONE = 0, K_ESC = 1000;

int read_key() {  // a character, '=' for Enter, '<' for Backspace, K_ESC, K_NONE
    int c;
#ifdef _WIN32
    c = _getch();
    if (c == 0 || c == 0xE0) { _getch(); return K_NONE; }  // arrows, F-keys
#else
    unsigned char ch;
    if (read(0, &ch, 1) != 1) return K_ESC;
    c = ch;
    if (c == 27) {  // lone Esc, or start of an arrow/F-key sequence
        auto ready = [](long usec) {
            fd_set fds;
            FD_ZERO(&fds);
            FD_SET(0, &fds);
            timeval tv{0, usec};
            return select(1, &fds, nullptr, nullptr, &tv) > 0;
        };
        if (!ready(30000)) return K_ESC;
        while (ready(10000) && read(0, &ch, 1) == 1) {}
        return K_NONE;
    }
#endif
    if (c == 27 || c == 3) return K_ESC;
    if (c == '\r' || c == '\n') return '=';
    if (c == 8 || c == 127) return '<';
    if (c == 'c') return 'C';
    return c;
}

std::string fit(const std::string &s) {  // right-align in WIDTH, keep the tail
    return s.size() > WIDTH ? s.substr(s.size() - WIDTH) : std::string(WIDTH - s.size(), ' ') + s;
}

void draw(const std::string &expr, const std::string &result, const std::string &lit) {
    std::string out = "\x1b[H\x1b[2J+-----------------------+\n";
    out += "|" + fit(expr) + "|\n|" + fit(result) + "|\n+-----------------------+\n";
    for (const auto &row : BUTTONS) {
        for (size_t c = 0; c < row.size(); c++) {
            std::string text = "[" + (row[c] == "=" ? "       =       " : " " + row[c] + " ") + "]";
            if (c) out += " ";
            out += row[c] == lit ? "\x1b[7m" + text + "\x1b[0m" : text;
        }
        out += "\n\n";
    }
    out += "Enter: =  Backspace: <  c: C  Esc: quit";
    std::cout << out << std::flush;
}

void tui() {
    std::string expr, result, lit;
    bool done = false;  // result of the last "=" is shown
    const std::string keys = "C()<0123456789.+-*/%^=", ops = "+-*/%^";
    for (;;) {
        draw(expr, result, lit);
        int k = read_key();
        if (k == K_ESC) return;
        lit.clear();
        if (k == K_NONE || k > 255 || keys.find((char)k) == std::string::npos) continue;
        char key = (char)k;
        lit = std::string(1, key);
        if (key == 'C') {
            expr.clear(); result.clear(); done = false;
        } else if (key == '=') {
            if (!expr.empty()) { result = evaluate(expr); done = true; }
        } else if (done) {  // start a new expression; an operator continues from the result
            if (ops.find(key) != std::string::npos && result.rfind("Error", 0) != 0) expr = result + key;
            else expr = key == '<' ? "" : std::string(1, key);
            result.clear();
            done = false;
        } else if (key == '<') {
            if (!expr.empty()) expr.pop_back();
        } else {
            expr += key;
        }
    }
}

int main(int argc, char **argv) {
    bool is_batch = !isatty(0);
    for (int i = 1; i < argc; i++)
        if (std::string(argv[i]) == "--batch") is_batch = true;
    if (is_batch) { batch(); return 0; }
#ifdef _WIN32
    HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
    DWORD mode;
    GetConsoleMode(h, &mode);
    SetConsoleMode(h, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING);
#else
    termios saved, raw;
    tcgetattr(0, &saved);
    raw = saved;
    raw.c_lflag &= ~(ICANON | ECHO | ISIG);
    tcsetattr(0, TCSANOW, &raw);
#endif
    std::cout << "\x1b[?1049h\x1b[?25l";  // alternate screen, hide cursor
    tui();
    std::cout << "\x1b[?25h\x1b[?1049l" << std::flush;
#ifndef _WIN32
    tcsetattr(0, TCSANOW, &saved);
#endif
    return 0;
}
