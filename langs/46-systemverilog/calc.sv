// Basic calculator in SystemVerilog, run by the Icarus Verilog simulator.
// REPL, or batch mode with +batch. Reads stdin through file descriptor 32'h8000_0000.
module calc;
  string s;          // expression being parsed
  int    p;          // current position
  string err;        // first error, or ""
  int    depth;      // nesting depth: ( unary-signs ^ being parsed

  function automatic void fail(string msg);
    if (err == "") err = msg;
  endfunction

  function automatic bit finite(real v);
    return (v == v) && (v <= 1.7976931348623157e308) && (v >= -1.7976931348623157e308);
  endfunction

  function automatic byte peek();
    while (p < s.len() && (s[p] == " " || s[p] == 8'd9 || s[p] == 8'd13 || s[p] == 8'd10))
      p++;
    return (p < s.len()) ? s[p] : 8'd0;
  endfunction

  function automatic bit is_digit(int i);
    return i < s.len() && s[i] >= "0" && s[i] <= "9";
  endfunction

  // exact remainder with the sign of the dividend, like C fmod: subtract |y|*2^k for k = n..0
  function automatic real fmod(real x, real y);
    real a, t;
    int k;
    a = (x < 0) ? -x : x;
    t = (y < 0) ? -y : y;
    if (!finite(a)) return a - a;
    if (a < t) return x;
    k = 0;
    while (t * 2.0 <= a) begin t = t * 2.0; k++; end
    while (k >= 0) begin
      if (a >= t) a = a - t;
      t = t / 2.0;
      k--;
    end
    return (x < 0) ? -a : a;
  endfunction

  function automatic void nest(int step);   // too deep is a syntax error
    depth += step;
    if (depth > 100) fail("syntax");
  endfunction

  function automatic real primary();
    real v;
    byte c;
    int start;
    string num;
    c = peek();
    if (c == "(") begin
      p++;
      nest(1);
      if (err != "") return 0.0;
      v = expr();
      nest(-1);
      if (peek() == ")") p++; else fail("syntax");
      return v;
    end
    if (is_digit(p) || (c == "." && is_digit(p + 1))) begin
      start = p;
      while (is_digit(p)) p++;
      if (p < s.len() && s[p] == ".") p++;
      while (is_digit(p)) p++;
      num = {"0", s.substr(start, p - 1)};          // ".5" -> "0.5"
      if (s[p - 1] == ".") num = {num, "0"};    // "5." -> "05.0"
      v = num.atoreal();
      if (!finite(v)) fail("math");             // too big for a double
      return v;
    end
    fail("syntax");
    return 0.0;
  endfunction

  function automatic real power();          // ^ (right-associative)
    real b, e, r;
    b = primary();
    if (peek() != "^") return b;
    p++;
    nest(1);
    if (err != "") return 0.0;
    e = unary();
    nest(-1);
    if (e == 0.0) return 1.0;
    if (b == 0.0) begin
      if (e < 0.0) fail("math");
      return 0.0;
    end
    if (b < 0.0) begin
      if (e != $floor(e)) begin fail("math"); return 0.0; end
      r = (-b) ** e;
      if (fmod(e, 2.0) != 0.0) r = -r;
    end else
      r = b ** e;
    if (!finite(r)) fail("math");
    return r;
  endfunction

  function automatic real unary();          // - +
    real v;
    byte sign;
    sign = peek();
    if (sign == "-" || sign == "+") begin
      p++;
      nest(1);
      if (err != "") return 0.0;
      v = unary();
      nest(-1);
      return (sign == "-") ? -v : v;
    end
    return power();
  endfunction

  function automatic real term();           // * / %
    real v, r;
    byte c;
    v = unary();
    c = peek();
    while (c == "*" || c == "/" || c == "%") begin
      p++;
      r = unary();
      if (c == "*") v = v * r;
      else if (r == 0.0) fail("division by zero");
      else if (c == "/") v = v / r;
      else v = fmod(v, r);
      c = peek();
    end
    return v;
  endfunction

  function automatic real expr();           // + -
    real v;
    byte c;
    v = term();
    c = peek();
    while (c == "+" || c == "-") begin
      p++;
      if (c == "+") v = v + term(); else v = v - term();
      c = peek();
    end
    return v;
  endfunction

  function automatic string evaluate(string text);
    real v;
    s = text;
    p = 0;
    depth = 0;
    err = "";
    v = expr();
    if (peek() != 0) fail("syntax");
    if (err == "" && !finite(v)) fail("math");
    if (err != "") return {"Error: ", err};
    return $sformatf("%.12g", v + 0.0);   // + 0.0 turns -0 into 0
  endfunction

  string ws;   // trim() works on this module variable: Icarus has no string methods on arguments

  function automatic string trim();
    int a, b;
    a = 0; b = ws.len() - 1;
    while (a <= b && (ws[a] == " " || ws[a] == 8'd9 || ws[a] == 8'd13 || ws[a] == 8'd10)) a++;
    while (b >= a && (ws[b] == " " || ws[b] == 8'd9 || ws[b] == 8'd13 || ws[b] == 8'd10)) b--;
    if (a > b) return "";
    return ws.substr(a, b);
  endfunction

  initial begin
    string line, w;
    bit interactive, done, nonblank, bad, ctl, pend_cr;
    int fd, c, len;
    byte b;
    fd = 32'h8000_0000;                     // standard input
    interactive = !$test$plusargs("batch");
    if (interactive) $write("Calculator (SystemVerilog). Type an expression, q to quit.\n> ");
    done = 0;
    while (!done) begin                     // Icarus has no break statement
      // Read a line byte by byte ($fgets stops at NUL and cuts long lines). A line over
      // 1000 bytes is only skipped; bad = byte outside the calculator alphabet, ctl = control
      // or non-ASCII byte, which is also kept out of line.
      line = ""; len = 0; nonblank = 0; bad = 0; ctl = 0; pend_cr = 0;
      c = $fgetc(fd);
      if (c == -1) done = 1;
      else begin
        while (c != 10 && c != -1) begin
          if (nonblank && len > 1000) begin      // the line is an error already: just skip it
            while (c != 10 && c != -1) c = $fgetc(fd);
          end else begin
            if (pend_cr) begin pend_cr = 0; bad = 1; nonblank = 1; len++; end   // CR inside the line
            if (c == 13) pend_cr = 1;                                       // dropped if last
            else begin
              len++;
              if (c != 32 && c != 9) nonblank = 1;
              if (c == 9 || (c >= 32 && c < 127)) begin
                b = c;
                if (len <= 1000) line = {line, b};
                if (!(c == 9 || c == 32 || (c >= "0" && c <= "9") || c == "+" || c == "-" || c == "*"
                      || c == "/" || c == "%" || c == "^" || c == "(" || c == ")" || c == ".")) bad = 1;
              end else begin bad = 1; ctl = 1; end
            end
          end
          if (c != 10 && c != -1) c = $fgetc(fd);
        end
        if (c == -1) done = 1;              // the last line has no newline
        ws = line;
        w = trim();
        if (interactive && !ctl && (w == "q" || w == "quit" || w == "exit")) done = 1;
        else begin
          if (nonblank) begin
            if (bad || len > 1000) $display("Error: syntax");
            else $display("%s", evaluate(line));
          end
          if (interactive) $write("> ");
          $fflush(32'h8000_0001);
        end
      end
    end
    $finish(0);                             // 0: no "finish called" message
  end
endmodule
