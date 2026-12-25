/* Basic calculator: terminal UI, or batch mode with --batch / piped stdin. */
#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

/* ---------- parser ---------- */

static const char *p;   /* current position in the expression */
static const char *err; /* first error, or NULL */

static void fail(const char *e) { if (!err) err = e; }
static int depth;       /* open ( + unary signs + pending ^ */

#define MAX_LEN 1000   /* longer lines are a syntax error */
#define MAX_DEPTH 100  /* deeper nesting is a syntax error */

/* Counts one nesting level; too deep is a syntax error. */
static void nest(int step) { depth += step; if (depth > MAX_DEPTH) fail("syntax"); }

static char peek(void) { while (isspace((unsigned char)*p)) p++; return *p; }

static double expr(void);

static double primary(void) {
    char c = peek();
    if (c == '(') {
        p++;
        nest(1);
        double v = expr();
        if (peek() == ')') p++; else fail("syntax");
        nest(-1);
        return v;
    }
    if (isdigit((unsigned char)c) || (c == '.' && isdigit((unsigned char)p[1]))) {
        char *end;
        double v = strtod(p, &end); /* the input has only digits and '.', so no exponent or hex */
        p = end;
        if (isinf(v)) fail("math"); /* too big for a double */
        return v;
    }
    fail("syntax");
    return 0;
}

static double unary(void);

static double power(void) { /* ^ is right-associative */
    double b = primary();
    if (peek() == '^') {
        p++;
        nest(1);
        double r = pow(b, unary());
        nest(-1);
        if (!isfinite(r)) fail("math");
        return r;
    }
    return b;
}

static double unary(void) {
    char c = peek();
    if (c == '-' || c == '+') {
        p++;
        nest(1);
        double v = unary();
        nest(-1);
        return c == '-' ? -v : v;
    }
    return power();
}

static double term(void) {
    double v = unary();
    for (char c = peek(); c == '*' || c == '/' || c == '%'; c = peek()) {
        p++;
        double r = unary();
        if (c == '*') v *= r;
        else if (r == 0) fail("division by zero");
        else v = c == '/' ? v / r : fmod(v, r);
    }
    return v;
}

static double expr(void) {
    double v = term();
    for (char c = peek(); c == '+' || c == '-'; c = peek()) {
        p++;
        v = c == '+' ? v + term() : v - term();
    }
    return v;
}

/* Writes the result or "Error: ..." into out. */
static void evaluate(const char *text, char *out, size_t size) {
    p = text;
    err = NULL;
    depth = 0;
    double v = expr();
    if (peek() != '\0') fail("syntax");
    if (!err && !isfinite(v)) fail("math");
    if (err) snprintf(out, size, "Error: %s", err);
    else snprintf(out, size, "%.12g", v + 0.0); /* + 0.0 turns -0 into 0 */
}

/* Reads lines as bytes (a NUL cannot hide in a line). Bad bytes and long lines are syntax errors. */
static void batch(void) {
    char line[MAX_LEN + 1], out[64];
    int c = 0;
    while (c != EOF) {
        size_t n = 0;       /* bytes in the line, without the newline */
        int prev = -1;      /* last byte, held back so that a trailing \r can be dropped */
        int blank = 1, bad = 0;
        while ((c = getc(stdin)) != EOF && c != '\n') {
            if (prev >= 0) {
                if (n < MAX_LEN) line[n] = (char)prev;
                n++;
                if (prev != ' ' && prev != '\t') blank = 0;
                if (!strchr("0123456789+-*/%^(). \t", prev) || prev == 0) bad = 1;
            }
            prev = c;
        }
        if (prev >= 0 && prev != '\r') {
            if (n < MAX_LEN) line[n] = (char)prev;
            n++;
            if (prev != ' ' && prev != '\t') blank = 0;
            if (!strchr("0123456789+-*/%^(). \t", prev) || prev == 0) bad = 1;
        }
        if (blank) continue;
        if (bad || n > MAX_LEN) { puts("Error: syntax"); fflush(stdout); continue; }
        line[n] = 0;
        evaluate(line, out, sizeof out);
        puts(out);
        fflush(stdout);
    }
}

/* ---------- terminal UI ---------- */

static const char *BUTTONS[6][4] = {
    {"C", "(", ")", "<"}, {"7", "8", "9", "/"}, {"4", "5", "6", "*"},
    {"1", "2", "3", "-"}, {"0", ".", "%", "+"}, {"^", "=", NULL, NULL},
};
#define WIDTH 23

enum { K_NONE = 0, K_ESC = 1000 };

static int read_key(void) { /* a character, '=' for Enter, '<' for Backspace, K_ESC, K_NONE */
    int c;
#ifdef _WIN32
    c = _getch();
    if (c == 0 || c == 0xE0) { _getch(); return K_NONE; } /* arrows, F-keys */
#else
    unsigned char ch;
    if (read(0, &ch, 1) != 1) return K_ESC;
    c = ch;
    if (c == 27) { /* lone Esc, or start of an arrow/F-key sequence */
        fd_set fds;
        struct timeval tv = {0, 30000};
        FD_ZERO(&fds); FD_SET(0, &fds);
        if (select(1, &fds, NULL, NULL, &tv) <= 0) return K_ESC;
        do { /* drain the sequence */
            if (read(0, &ch, 1) != 1) break;
            FD_ZERO(&fds); FD_SET(0, &fds);
            tv.tv_sec = 0; tv.tv_usec = 10000;
        } while (select(1, &fds, NULL, NULL, &tv) > 0);
        return K_NONE;
    }
#endif
    if (c == 27 || c == 3) return K_ESC;
    if (c == '\r' || c == '\n') return '=';
    if (c == 8 || c == 127) return '<';
    if (c == 'c') return 'C';
    return c;
}

static void draw(const char *expr_s, const char *result, int lit) {
    size_t n;
    printf("\x1b[H\x1b[2J+-----------------------+\n");
    n = strlen(expr_s);
    printf("|%*s|\n", WIDTH, n > WIDTH ? expr_s + n - WIDTH : expr_s);
    n = strlen(result);
    printf("|%*s|\n", WIDTH, n > WIDTH ? result + n - WIDTH : result);
    printf("+-----------------------+\n");
    for (int r = 0; r < 6; r++) {
        for (int c = 0; c < 4 && BUTTONS[r][c]; c++) {
            const char *b = BUTTONS[r][c];
            int on = b[0] == lit;
            printf("%s%s[%s]%s", c ? " " : "", on ? "\x1b[7m" : "",
                   b[0] == '=' ? "       =       " : (char[]){' ', b[0], ' ', 0}, on ? "\x1b[0m" : "");
        }
        printf("\n\n");
    }
    printf("Enter: =  Backspace: <  c: C  Esc: quit");
    fflush(stdout);
}

static void tui(void) {
    char expr_s[256] = "", result[64] = "";
    int done = 0, lit = 0; /* done: result of the last "=" is shown */
    for (;;) {
        draw(expr_s, result, lit);
        int k = read_key();
        if (k == K_ESC) return;
        lit = 0;
        if (k == K_NONE || k > 255 || !strchr("C()<0123456789.+-*/%^=", k)) continue;
        lit = k;
        size_t n = strlen(expr_s);
        if (k == 'C') {
            expr_s[0] = result[0] = 0;
            done = 0;
        } else if (k == '=') {
            if (n) { evaluate(expr_s, result, sizeof result); done = 1; }
        } else if (done) { /* start a new expression; an operator continues from the result */
            if (strchr("+-*/%^", k) && strncmp(result, "Error", 5) != 0)
                snprintf(expr_s, sizeof expr_s, "%s%c", result, k);
            else if (k == '<') expr_s[0] = 0;
            else snprintf(expr_s, sizeof expr_s, "%c", k);
            result[0] = 0;
            done = 0;
        } else if (k == '<') {
            if (n) expr_s[n - 1] = 0;
        } else if (n + 1 < sizeof expr_s) {
            expr_s[n] = (char)k;
            expr_s[n + 1] = 0;
        }
    }
}

int main(int argc, char **argv) {
    int is_batch = !isatty(0);
    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "--batch")) is_batch = 1;
    if (is_batch) { batch(); return 0; }
#ifdef _WIN32
    HANDLE h = GetStdHandle(STD_OUTPUT_HANDLE);
    DWORD mode;
    GetConsoleMode(h, &mode);
    SetConsoleMode(h, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING);
#else
    struct termios saved, raw;
    tcgetattr(0, &saved);
    raw = saved;
    raw.c_lflag &= ~(ICANON | ECHO | ISIG);
    tcsetattr(0, TCSANOW, &raw);
#endif
    printf("\x1b[?1049h\x1b[?25l"); /* alternate screen, hide cursor */
    tui();
    printf("\x1b[?25h\x1b[?1049l");
    fflush(stdout);
#ifndef _WIN32
    tcsetattr(0, TCSANOW, &saved);
#endif
    return 0;
}
