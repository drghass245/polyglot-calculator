// Basic calculator: REPL, or batch mode with --batch / piped stdin.
const std = @import("std");

const CalcError = error{ Syntax, DivisionByZero, Math };

const max_len = 1000; // longer lines are a syntax error
const max_depth = 100; // deeper nesting of ( unary-signs ^ is a syntax error

const Parser = struct {
    s: []const u8,
    p: usize = 0,
    depth: u32 = 0,

    fn nest(self: *Parser, up: bool) CalcError!void {
        if (up) self.depth += 1 else self.depth -= 1;
        if (self.depth > max_depth) return CalcError.Syntax;
    }

    fn peek(self: *Parser) u8 {
        while (self.p < self.s.len and (self.s[self.p] == ' ' or self.s[self.p] == '\t' or self.s[self.p] == '\r')) self.p += 1;
        return if (self.p < self.s.len) self.s[self.p] else 0;
    }

    fn digitAt(self: *Parser, i: usize) bool {
        return i < self.s.len and std.ascii.isDigit(self.s[i]);
    }

    fn expr(self: *Parser) CalcError!f64 { // + -
        var v = try self.term();
        while (true) {
            const c = self.peek();
            if (c != '+' and c != '-') return v;
            self.p += 1;
            const r = try self.term();
            v = if (c == '+') v + r else v - r;
        }
    }

    fn term(self: *Parser) CalcError!f64 { // * / %
        var v = try self.unary();
        while (true) {
            const c = self.peek();
            if (c != '*' and c != '/' and c != '%') return v;
            self.p += 1;
            const r = try self.unary();
            if (c == '*') {
                v *= r;
            } else if (r == 0) {
                return CalcError.DivisionByZero;
            } else if (c == '/') {
                v /= r;
            } else {
                v = @rem(v, r); // sign of the dividend, like C fmod
            }
        }
    }

    fn unary(self: *Parser) CalcError!f64 { // - +
        const c = self.peek();
        if (c == '-' or c == '+') {
            self.p += 1;
            try self.nest(true);
            const v = try self.unary();
            try self.nest(false);
            return if (c == '-') -v else v;
        }
        return self.power();
    }

    fn power(self: *Parser) CalcError!f64 { // ^ (right-associative)
        const base = try self.primary();
        if (self.peek() != '^') return base;
        self.p += 1;
        try self.nest(true);
        const exp = try self.unary();
        try self.nest(false);
        const r = std.math.pow(f64, base, exp);
        if (!std.math.isFinite(r)) return CalcError.Math;
        return r;
    }

    fn primary(self: *Parser) CalcError!f64 {
        const c = self.peek();
        if (c == '(') {
            self.p += 1;
            try self.nest(true);
            const v = try self.expr();
            if (self.peek() != ')') return CalcError.Syntax;
            self.p += 1;
            try self.nest(false);
            return v;
        }
        if (self.digitAt(self.p) or (c == '.' and self.digitAt(self.p + 1))) {
            const start = self.p;
            while (self.digitAt(self.p)) self.p += 1;
            if (self.p < self.s.len and self.s[self.p] == '.') self.p += 1;
            while (self.digitAt(self.p)) self.p += 1;
            const v = std.fmt.parseFloat(f64, self.s[start..self.p]) catch return CalcError.Syntax;
            if (std.math.isInf(v)) return CalcError.Math; // too big for a double
            return v;
        }
        return CalcError.Syntax;
    }
};

// Same output as C printf("%.12g"). Zig's own formatting gives only 17 exact digits, so the
// exact decimal value of the double is built as a big integer and rounded here, ties to even.
fn format12(buf: []u8, v: f64) ![]const u8 {
    if (v == 0) return "0";
    const Big = std.math.big.int.Managed;
    const alloc = std.heap.page_allocator;
    const bits: u64 = @bitCast(@abs(v));
    const biased: i32 = @intCast((bits >> 52) & 0x7FF);
    var mant: u64 = bits & ((@as(u64, 1) << 52) - 1);
    var e2: i32 = -1074;
    if (biased != 0) {
        mant |= @as(u64, 1) << 52;
        e2 = biased - 1075;
    }
    // |v| = mant * 2^e2 = n / 10^frac
    var n = try Big.initSet(alloc, mant);
    defer n.deinit();
    var frac: i32 = 0;
    if (e2 >= 0) {
        try n.shiftLeft(&n, @intCast(e2));
    } else {
        var five = try Big.initSet(alloc, 5);
        defer five.deinit();
        try five.pow(&five, @intCast(-e2));
        try n.mul(&n, &five);
        frac = -e2;
    }
    const s = try n.toString(alloc, 10, .lower);
    defer alloc.free(s);
    var exp: i32 = @as(i32, @intCast(s.len)) - 1 - frac;
    var head: u64 = 0;
    for (0..12) |i| head = head * 10 + (if (i < s.len) s[i] - '0' else 0);
    if (s.len > 12) {
        const tail_nonzero = for (s[13..]) |c| {
            if (c != '0') break true;
        } else false;
        if (s[12] > '5' or (s[12] == '5' and (tail_nonzero or head % 2 == 1))) head += 1;
    }
    if (head >= 1_000_000_000_000) {
        head /= 10;
        exp += 1;
    }
    var dbuf: [16]u8 = undefined;
    const d = std.mem.trimRight(u8, try std.fmt.bufPrint(&dbuf, "{d}", .{head}), "0");
    const sign: []const u8 = if (v < 0) "-" else "";
    const zeros = "000000000000";
    if (exp < -4 or exp >= 12) {
        const a: u32 = @intCast(if (exp < 0) -exp else exp);
        if (d.len > 1)
            return std.fmt.bufPrint(buf, "{s}{c}.{s}e{s}{d:0>2}", .{ sign, d[0], d[1..], if (exp < 0) "-" else "+", a });
        return std.fmt.bufPrint(buf, "{s}{c}e{s}{d:0>2}", .{ sign, d[0], if (exp < 0) "-" else "+", a });
    }
    const e: usize = @intCast(if (exp < 0) 0 else exp);
    if (exp < 0) return std.fmt.bufPrint(buf, "{s}0.{s}{s}", .{ sign, zeros[0..@intCast(-exp - 1)], d });
    if (d.len <= e + 1) return std.fmt.bufPrint(buf, "{s}{s}{s}", .{ sign, d, zeros[0 .. e + 1 - d.len] });
    return std.fmt.bufPrint(buf, "{s}{s}.{s}", .{ sign, d[0 .. e + 1], d[e + 1 ..] });
}

fn evaluate(buf: []u8, line: []const u8) ![]const u8 {
    if (line.len > max_len) return errorText(CalcError.Syntax);
    for (line) |c| {
        if (!std.ascii.isDigit(c) and std.mem.indexOfScalar(u8, "+-*/%^(). \t", c) == null)
            return errorText(CalcError.Syntax);
    }
    var parser = Parser{ .s = line };
    const result = parser.expr() catch |e| return errorText(e);
    if (parser.peek() != 0) return errorText(CalcError.Syntax);
    if (!std.math.isFinite(result)) return errorText(CalcError.Math);
    return format12(buf, result + 0.0); // + 0.0 turns -0 into 0
}

fn errorText(e: CalcError) []const u8 {
    return switch (e) {
        CalcError.Syntax => "Error: syntax",
        CalcError.DivisionByZero => "Error: division by zero",
        CalcError.Math => "Error: math",
    };
}

pub fn main() !void {
    // argsWithAllocator works on every system (plain args() is not available on Windows)
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    var args = try std.process.argsWithAllocator(arena.allocator());
    defer args.deinit();
    var batch = false;
    while (args.next()) |a| {
        if (std.mem.eql(u8, a, "--batch")) batch = true;
    }
    const stdin_file = std.fs.File.stdin();
    const interactive = !batch and stdin_file.isTty();

    var in_buf: [4096]u8 = undefined;
    var out_buf: [4096]u8 = undefined;
    var reader = stdin_file.reader(&in_buf);
    var writer = std.fs.File.stdout().writer(&out_buf);
    const in = &reader.interface;
    const out = &writer.interface;

    if (interactive) try out.writeAll("Calculator (Zig). Type an expression, q to quit.\n> ");
    try out.flush();
    var res: [128]u8 = undefined;
    while (true) {
        var blank = true; // the line holds only spaces and tabs
        var at_end = false;
        var line: []const u8 = "";
        var too_long = false;
        if (in.takeDelimiterExclusive('\n')) |raw| {
            line = if (std.mem.endsWith(u8, raw, "\r")) raw[0 .. raw.len - 1] else raw;
            blank = std.mem.trim(u8, line, " \t").len == 0;
        } else |e| switch (e) {
            error.EndOfStream => break,
            error.StreamTooLong => {
                // The line does not fit the buffer: skip the rest of it, then report it.
                too_long = true;
                while (true) {
                    const b = in.buffered();
                    const nl = std.mem.indexOfScalar(u8, b, '\n');
                    var part = b[0 .. nl orelse b.len];
                    if (nl != null and std.mem.endsWith(u8, part, "\r")) part = part[0 .. part.len - 1];
                    if (std.mem.trim(u8, part, " \t").len != 0) blank = false;
                    in.toss(if (nl) |i| i + 1 else b.len);
                    if (nl != null) break;
                    in.fillMore() catch |e2| switch (e2) {
                        error.EndOfStream => {
                            at_end = true;
                            break;
                        },
                        else => return e2,
                    };
                }
            },
            else => return e,
        }
        const w = std.mem.trim(u8, line, " \t");
        if (interactive and (std.mem.eql(u8, w, "q") or std.mem.eql(u8, w, "quit") or std.mem.eql(u8, w, "exit"))) break;
        if (too_long) {
            if (!blank) try out.writeAll("Error: syntax\n");
        } else if (!blank) {
            try out.writeAll(try evaluate(&res, line));
            try out.writeAll("\n");
        }
        if (at_end) break;
        if (interactive) try out.writeAll("> ");
        try out.flush();
    }
    try out.flush();
}
