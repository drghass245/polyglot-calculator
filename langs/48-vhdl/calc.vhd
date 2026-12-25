-- Basic calculator in VHDL-2008, run by the GHDL simulator.
-- REPL, or batch mode with the generic BATCH = true (run.sh passes it for --batch).
library ieee;
use ieee.math_real.all;
use std.textio.all;

entity calc is
  generic (BATCH : boolean := false);
end entity;

architecture sim of calc is
begin
  main : process
    variable s   : line;                 -- expression being parsed
    variable p   : natural;              -- current position (1-based)
    variable err : line;                 -- first error, or null
    variable c   : character;
    variable pend_cr : boolean;          -- a CR that is dropped if the line ends here
    variable eol : boolean;
    variable o   : line;
    variable w   : line;
    type char_file is file of character;
    file stdin : char_file open read_mode is "STD_INPUT";   -- 'input' reads long lines very slowly
    variable depth : natural;            -- nesting depth: ( unary-signs ^ being parsed

    procedure fail (msg : string) is
    begin
      if err = null then err := new string'(msg); end if;
    end procedure;

    impure function finite (v : real) return boolean is
    begin
      return v = v and v <= 1.7976931348623157e308 and v >= -1.7976931348623157e308;
    end function;

    procedure nest (step : integer) is     -- too deep is a syntax error
    begin
      depth := depth + step;
      if depth > 100 then fail("syntax"); end if;
    end procedure;

    -- GHDL stops with a bound check failure when a REAL result would be infinite, so
    -- overflow is looked for before the operation (with a tiny margin for rounding)
    impure function fits_mul (x, y : real) return boolean is
    begin
      return not (abs(x) > 1.0 and abs(y) > 1.0 and abs(x) > 1.7976931348623157e308 / abs(y) * (1.0 - 1.0e-15));
    end function;

    impure function fits_div (x, y : real) return boolean is
    begin
      return not (abs(y) < 1.0 and abs(x) > 1.7976931348623157e308 * abs(y) * (1.0 - 1.0e-15));
    end function;

    impure function fits_add (x, y : real) return boolean is
    begin
      return not (((x > 0.0 and y > 0.0) or (x < 0.0 and y < 0.0))
                  and abs(x) > (1.7976931348623157e308 - abs(y)) * (1.0 - 1.0e-15));
    end function;

    impure function peek return character is
    begin
      while p <= s'length and (s(p) = ' ' or s(p) = HT or s(p) = CR) loop
        p := p + 1;
      end loop;
      if p <= s'length then return s(p); else return NUL; end if;
    end function;

    impure function is_digit (i : natural) return boolean is
    begin
      return i <= s'length and s(i) >= '0' and s(i) <= '9';
    end function;

    -- 10 ** n for n >= 0 by repeated squaring (inf when too big)
    impure function pow10 (n : natural) return real is
      variable r : real := 1.0;
      variable b : real := 10.0;
      variable k : natural := n;
    begin
      while k > 0 loop
        if k mod 2 = 1 then r := r * b; end if;
        k := k / 2;
        if k > 0 then b := b * b; end if;
      end loop;
      return r;
    end function;

    -- exact remainder with the sign of the dividend, like C fmod: subtract |y|*2^k for k = n..0
    impure function fmod (x, y : real) return real is
      variable a, t : real;
      variable k : integer := 0;
    begin
      a := abs(x); t := abs(y);
      if not finite(a) then return a - a; end if;
      if a < t then return x; end if;
      while t * 2.0 <= a loop t := t * 2.0; k := k + 1; end loop;
      while k >= 0 loop
        if a >= t then a := a - t; end if;
        t := t / 2.0; k := k - 1;
      end loop;
      if x < 0.0 then return -a; else return a; end if;
    end function;

    procedure expr (v : out real);
    procedure unary (v : out real);

    procedure primary (v : out real) is
      variable start : natural;
      variable num : line;
      variable good : boolean;
      variable has_dot : boolean;
      variable m : real;
      variable e10 : integer;
    begin
      v := 0.0;
      if peek = '(' then
        p := p + 1;
        nest(1);
        if err /= null then return; end if;
        expr(v);
        nest(-1);
        if peek = ')' then p := p + 1; else fail("syntax"); end if;
      elsif is_digit(p) or (peek = '.' and is_digit(p + 1)) then
        start := p;
        while is_digit(p) loop p := p + 1; end loop;
        if p <= s'length and s(p) = '.' then p := p + 1; end if;
        while is_digit(p) loop p := p + 1; end loop;
        -- a VHDL real literal needs digits on both sides of a point: "7" -> "07.0", "5." -> "05.0"
        num := new string'("0" & s(start to p - 1));
        has_dot := false;
        for i in start to p - 1 loop
          if s(i) = '.' then has_dot := true; end if;
        end loop;
        if not has_dot then num := new string'(num.all & ".0");
        elsif s(p - 1) = '.' then num := new string'(num.all & "0");
        end if;
        if p - start <= 25 then
          read(num, v, good);
          if not good then fail("syntax"); end if;
        else
          -- long literal: 15 significant digits as an exact integer m, scaled by 10 ** e10
          m := 0.0; e10 := 0; has_dot := false;
          for i in start to p - 1 loop
            if s(i) = '.' then
              has_dot := true;
            elsif m < 9.0e14 then
              m := m * 10.0 + real(character'pos(s(i)) - 48);
              if has_dot then e10 := e10 - 1; end if;
            elsif not has_dot then
              e10 := e10 + 1;
            end if;
          end loop;
          if m = 0.0 then
            v := 0.0;
          elsif e10 >= 0 then
            -- decimal exponent of the result = floor(log10 m) + e10; 308 is the largest
            -- that fits (so no overflow can happen in the multiplication)
            if integer(floor(log10(m))) + e10 > 308 then
              fail("math"); v := 0.0;
            elsif fits_mul(m, pow10(e10)) then
              v := m * pow10(e10);
            else
              fail("math"); v := 0.0;
            end if;
          elsif e10 < -340 then
            v := 0.0;                   -- rounds to 0
          elsif e10 >= -300 then
            v := m / pow10(-e10);
          else                          -- 10 ** 309 does not exist: divide in two steps
            v := m / pow10(300) / pow10(-e10 - 300);
          end if;
        end if;
        if not finite(v) then fail("math"); end if;     -- too big for a double
      else
        fail("syntax");
        v := 0.0;
      end if;
    end procedure;

    procedure power (v : out real) is       -- ^ (right-associative)
      variable b, e, r : real;
    begin
      primary(b);
      if peek /= '^' then v := b; return; end if;
      p := p + 1;
      nest(1);
      if err /= null then v := 0.0; return; end if;
      unary(e);
      nest(-1);
      if e = 0.0 then v := 1.0; return; end if;
      if b = 0.0 then
        if e < 0.0 then fail("math"); end if;
        v := 0.0; return;
      end if;
      -- math_real's ** returns REAL'HIGH and prints a note on overflow: check first
      -- (the product is only formed when it cannot overflow)
      if log(abs(b)) /= 0.0 and abs(e) > 1.0e4 / abs(log(abs(b))) then
        if (e > 0.0) = (log(abs(b)) > 0.0) then fail("math"); end if;
        v := 0.0; return;
      end if;
      if e * log(abs(b)) > 709.78 then fail("math"); v := 0.0; return; end if;
      if e * log(abs(b)) < -745.2 then v := 0.0; return; end if;
      if b < 0.0 then
        if e /= floor(e) then fail("math"); v := 0.0; return; end if;
        r := (-b) ** e;
        if fmod(e, 2.0) /= 0.0 then r := -r; end if;
      else
        r := b ** e;
      end if;
      if not finite(r) then fail("math"); end if;
      v := r;
    end procedure;

    procedure unary (v : out real) is       -- - +
      variable x : real;
      variable c : character;
    begin
      if peek = '-' or peek = '+' then
        c := peek;
        p := p + 1;
        nest(1);
        if err /= null then v := 0.0; return; end if;
        unary(x);
        nest(-1);
        if c = '-' then v := -x; else v := x; end if;
      else power(v);
      end if;
    end procedure;

    procedure term (v : out real) is        -- * / %
      variable x, r : real;
      variable c : character;
    begin
      unary(x);
      c := peek;
      while c = '*' or c = '/' or c = '%' loop
        p := p + 1;
        unary(r);
        if c = '*' then
          if fits_mul(x, r) then x := x * r; else fail("math"); end if;
        elsif r = 0.0 then fail("division by zero");
        elsif c = '/' then
          if fits_div(x, r) then x := x / r; else fail("math"); end if;
        else x := fmod(x, r);
        end if;
        c := peek;
      end loop;
      v := x;
    end procedure;

    procedure expr (v : out real) is        -- + -
      variable x, r : real;
      variable c : character;
    begin
      term(x);
      c := peek;
      while c = '+' or c = '-' loop
        p := p + 1;
        term(r);
        if c = '-' then r := -r; end if;
        if fits_add(x, r) then x := x + r; else fail("math"); end if;
        c := peek;
      end loop;
      v := x;
    end procedure;

    impure function trimmed (t : string) return string is
      variable a : integer := t'low;
      variable b : integer := t'high;
    begin
      while a <= b and (t(a) = ' ' or t(a) = HT) loop a := a + 1; end loop;
      while b >= a and (t(b) = ' ' or t(b) = HT) loop b := b - 1; end loop;
      if a > b then return ""; end if;
      return t(a to b);
    end function;

    -- the line being read (see the main loop)
    variable buf      : string(1 to 1000);
    variable len      : natural;     -- its length without a final CR
    variable nonblank : boolean;     -- has a byte other than space and tab
    variable bad      : boolean;     -- has a byte outside 0-9 + - * / % ^ ( ) . space tab

    procedure add_char (c : character) is
    begin
      len := len + 1;
      if len <= 1000 then buf(len) := c; end if;
      if c /= ' ' and c /= HT then nonblank := true; end if;
      if not ((c >= '0' and c <= '9') or c = ' ' or c = HT or c = '+' or c = '-' or c = '*'
              or c = '/' or c = '%' or c = '^' or c = '(' or c = ')' or c = '.') then
        bad := true;
      end if;
    end procedure;

    variable v : real;
  begin
    if not BATCH then
      write(o, string'("Calculator (VHDL). Type an expression, q to quit."));
      writeline(output, o);
      write(o, string'("> "));
      write(output, o.all);
      deallocate(o);
    end if;
    while not endfile(stdin) loop
      -- read one line byte by byte: any length, any byte, one output line per input line
      len := 0; nonblank := false; bad := false; pend_cr := false; eol := false;
      while not eol and not endfile(stdin) loop
        read(stdin, c);
        if c = LF then
          eol := true;
        else
          if pend_cr then add_char(CR); pend_cr := false; end if;   -- CR inside the line
          if c = CR then pend_cr := true; else add_char(c); end if;
        end if;
      end loop;
      s := new string'(buf(1 to minimum(len, 1000)));
      w := new string'(trimmed(s.all));
      exit when not BATCH and (w.all = "q" or w.all = "quit" or w.all = "exit");
      if nonblank and (len > 1000 or bad) then
        write(o, string'("Error: syntax"));
        writeline(output, o);
      elsif nonblank then
        p := 1;
        err := null;
        depth := 0;
        expr(v);
        if peek /= NUL then fail("syntax"); end if;
        if err = null and not finite(v) then fail("math"); end if;
        if err /= null then
          write(o, "Error: " & err.all);
        else
          write(o, to_string(v + 0.0, "%.12g"));   -- + 0.0 turns -0 into 0
        end if;
        writeline(output, o);
      end if;
      if not BATCH then write(output, string'("> ")); end if;
    end loop;
    wait;   -- the process stops; with nothing else to do the simulation ends
  end process;
end architecture;
