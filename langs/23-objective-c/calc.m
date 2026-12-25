// Basic calculator: REPL, or batch mode with --batch / piped stdin.
// Objective-C without Foundation: the parser is a class on the runtime's root class Object.
#import <objc/Object.h>
#import <objc/runtime.h>
#include <ctype.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <io.h>
#define isatty _isatty
#else
#include <unistd.h>
#endif

#define MAX_LEN 1000   // longer lines are a syntax error
#define MAX_DEPTH 100  // deeper nesting is a syntax error

@interface Parser : Object {
    const char *p;      // current position in the expression
    const char *error;  // first error, or NULL
    int depth;          // open ( + unary signs + pending ^
}
- (const char *)evaluate:(const char *)text into:(char *)buf size:(size_t)size;
- (double)expr;
- (double)unary;
@end

@implementation Parser

- (void)fail:(const char *)message {
    if (!error) error = message;
}

- (void)nest:(int)step {
    depth += step;
    if (depth > MAX_DEPTH) [self fail:"syntax"];
}

- (char)peek {
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
    return *p;
}

- (double)primary {
    char c = [self peek];
    if (c == '(') {
        p++;
        [self nest:1];
        double v = [self expr];
        if ([self peek] == ')') p++; else [self fail:"syntax"];
        [self nest:-1];
        return v;
    }
    if (isdigit((unsigned char)c) || (c == '.' && isdigit((unsigned char)p[1]))) {
        char *end;
        double v = strtod(p, &end);  // the input has only digits and '.', so no exponent or hex
        p = end;
        if (isinf(v)) [self fail:"math"];  // too big for a double
        return v;
    }
    [self fail:"syntax"];
    return 0;
}

- (double)power { // ^ (right-associative)
    double b = [self primary];
    if ([self peek] != '^') return b;
    p++;
    [self nest:1];
    double r = pow(b, [self unary]);
    [self nest:-1];
    if (!isfinite(r)) [self fail:"math"];
    return r;
}

- (double)unary { // - +
    char c = [self peek];
    if (c != '-' && c != '+') return [self power];
    p++;
    [self nest:1];
    double v = [self unary];
    [self nest:-1];
    return c == '-' ? -v : v;
}

- (double)term { // * / %
    double v = [self unary];
    for (char c = [self peek]; c == '*' || c == '/' || c == '%'; c = [self peek]) {
        p++;
        double r = [self unary];
        if (c == '*') v *= r;
        else if (r == 0) [self fail:"division by zero"];
        else v = c == '/' ? v / r : fmod(v, r);
    }
    return v;
}

- (double)expr { // + -
    double v = [self term];
    for (char c = [self peek]; c == '+' || c == '-'; c = [self peek]) {
        p++;
        v = c == '+' ? v + [self term] : v - [self term];
    }
    return v;
}

- (const char *)evaluate:(const char *)text into:(char *)buf size:(size_t)size {
    p = text;
    error = NULL;
    depth = 0;
    double v = [self expr];
    if ([self peek] != '\0') [self fail:"syntax"];
    if (!error && !isfinite(v)) [self fail:"math"];
    if (error) snprintf(buf, size, "Error: %s", error);
    else snprintf(buf, size, "%.12g", v + 0.0); // + 0.0 turns -0 into 0
    return buf;
}

@end

static char line[MAX_LEN + 1];
static size_t len;        // bytes in the line (may exceed MAX_LEN; only MAX_LEN are kept)
static int blank, bad;    // only spaces/tabs; has a byte that is not allowed

static void add_byte(int c) {
    if (len < MAX_LEN) line[len] = (char)c;
    len++;
    if (c != ' ' && c != '\t') blank = 0;
    if (c == 0 || !strchr("0123456789+-*/%^(). \t", c)) bad = 1;
}

// Reads one line as bytes (a NUL cannot hide in it); a trailing \r is dropped.
// Returns 0 at end of input.
static int read_line(void) {
    int c, prev = -1;  // prev: last byte, held back so that a trailing \r can be dropped
    len = 0;
    blank = 1;
    bad = 0;
    while ((c = getc(stdin)) != EOF && c != '\n') {
        if (prev >= 0) add_byte(prev);
        prev = c;
    }
    if (c == EOF && prev < 0) return 0;
    if (prev >= 0 && prev != '\r') add_byte(prev);
    line[len < MAX_LEN ? len : MAX_LEN] = 0;
    return 1;
}

int main(int argc, char **argv) {
    int interactive = isatty(0);
    for (int i = 1; i < argc; i++)
        if (!strcmp(argv[i], "--batch")) interactive = 0;
    // the runtime's root class has no +new, so create the instance through the runtime
    Parser *parser = class_createInstance(objc_getClass("Parser"), 0);
    char result[64], word[16];  // ("out" is an Objective-C keyword)
    if (interactive) printf("Calculator (Objective-C). Type an expression, q to quit.\n> ");
    fflush(stdout);
    while (read_line()) {
        word[0] = 0;
        if (len <= MAX_LEN) sscanf(line, " %15s", word);
        if (interactive && (!strcmp(word, "q") || !strcmp(word, "quit") || !strcmp(word, "exit"))) break;
        if (!blank && (bad || len > MAX_LEN)) puts("Error: syntax");
        else if (!blank) puts([parser evaluate:line into:result size:sizeof result]);
        if (interactive) printf("> ");
        fflush(stdout);
    }
    return 0;
}
