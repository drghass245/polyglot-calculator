-- Basic calculator in SQL (SQLite). Every line of the file named by :f is one expression.
-- All parsing and arithmetic happen in this one query: a shunting-yard parser driven by a
-- recursive CTE, with JSON arrays as the value stack and the operator stack.
-- Each step of the parser takes three rows:
--   phase 0 -> 1: read the current character, the top operator and the top two values
--   phase 1 -> 2: decide the action and precompute the result of applying the top operator
--   phase 2 -> 0: perform the action
-- Operators on the stack: + - * / % ^, 'u' (unary minus), 'p' (unary plus), '(' ;
-- precedence: +- 1, */% 2, u p 3, ^ 4. dep counts the '(' u p ^ entries on the stack (nesting depth).
-- Lines are cut from the input as bytes (blob), so NUL bytes and huge lines are harmless:
-- a line that is too long or has a byte outside 0-9 + - * / % ^ ( ) . space tab never reaches the parser.
-- Numbers are kept in the JSON stack as 17-digit text (JSON reals would keep only 15 digits);
-- infinity as '9e999', nan as null.
.mode list
.headers off
WITH RECURSIVE
  lines(n, line, rest) AS (
    SELECT 0, NULL, readfile(:f)
    UNION ALL
    SELECT n + 1,
           CASE WHEN instr(rest, x'0a') > 0 THEN substr(rest, 1, instr(rest, x'0a') - 1) ELSE rest END,
           CASE WHEN instr(rest, x'0a') > 0 THEN substr(rest, instr(rest, x'0a') + 1) END
    FROM lines WHERE length(rest) > 0
  ),
  -- one trailing CR is dropped; kind: 0 = evaluate, 1 = blank (no output), 2 = syntax error
  chk(n, line, kind) AS MATERIALIZED (
    SELECT n, line,
      CASE WHEN length(line) = 0 THEN 1
           WHEN instr(line, x'00') > 0 THEN 2
           WHEN trim(CAST(line AS TEXT), ' ' || char(9)) = '' THEN 1
           WHEN length(line) > 1000 THEN 2
           WHEN CAST(line AS TEXT) GLOB '*[^0-9+*/%^(). ' || char(9) || '-]*' THEN 2
           ELSE 0 END
    FROM (SELECT n, CASE WHEN substr(line, -1) = x'0d' THEN substr(line, 1, length(line) - 1) ELSE line END AS line
          FROM lines WHERE n > 0)
  ),
  s(n, e, phase, pos, num, vals, ops, expect, dep, err, done, c, top, l, r, act, res) AS (
    SELECT n, CAST(line AS TEXT), 0, 1, '', '[]', '[]', 1, 0, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL
    FROM chk WHERE kind = 0

    UNION ALL
    SELECT n, e, 1, pos, num, vals, ops, expect, dep, err, done,
           substr(e, pos, 1), json_extract(ops, '$[#-1]'),
           CAST(json_extract(vals, '$[#-2]') AS REAL), CAST(json_extract(vals, '$[#-1]') AS REAL), NULL, NULL
    FROM s WHERE phase = 0 AND err IS NULL AND done = 0

    UNION ALL
    SELECT n, e, 2, pos, num, vals, ops, expect, dep, err, done, c, top, l, r,
      CASE
        WHEN num <> '' AND (c GLOB '[0-9]' OR (c = '.' AND instr(num, '.') = 0)) THEN 'append'
        WHEN num <> '' THEN 'flush'
        WHEN c IN (' ', char(9)) THEN 'skip'
        WHEN expect = 1 THEN                        -- expecting an operand
          CASE WHEN c GLOB '[0-9.]' THEN 'start'
               WHEN c IN ('(', '-', '+') THEN 'push'
               ELSE 'syntax' END
        WHEN c IN ('+', '-', '*', '/', '%', '^') THEN  -- binary operator
          CASE WHEN ifnull(top, '(') <> '('
                    AND (CAST(substr('11222343', instr('+-*/%u^p', top), 1) AS INTEGER)
                           > CAST(substr('11222343', instr('+-*/%u^p', c), 1) AS INTEGER)
                         OR (top = c AND c <> '^')
                         OR (instr('+-', top) > 0 AND instr('+-', c) > 0)
                         OR (instr('*/%', top) > 0 AND instr('*/%', c) > 0))
               THEN 'apply' ELSE 'push' END
        WHEN c = ')' THEN CASE WHEN top IS NULL THEN 'syntax' WHEN top = '(' THEN 'close' ELSE 'apply' END
        WHEN c = '' THEN CASE WHEN top IS NULL THEN 'done' WHEN top = '(' THEN 'syntax' ELSE 'apply' END
        ELSE 'syntax'
      END,
      CASE top
        WHEN '+' THEN l + r
        WHEN '-' THEN l - r
        WHEN '*' THEN l * r
        WHEN '/' THEN CASE WHEN r <> 0 THEN l / r END
        WHEN '%' THEN CASE WHEN r <> 0 THEN mod(l, r) END  -- sign of the dividend, like C fmod
        WHEN '^' THEN pow(l, r)
        WHEN 'u' THEN -r
        WHEN 'p' THEN r
      END
    FROM s WHERE phase = 1

    UNION ALL
    SELECT n, e, 0,
      pos + (act IN ('append', 'skip', 'start', 'push', 'close')),
      CASE act WHEN 'append' THEN num || c WHEN 'start' THEN c WHEN 'flush' THEN '' ELSE num END,
      CASE act
        WHEN 'flush' THEN json_insert(vals, '$[#]', printf('%!.17g', CAST(num AS REAL)))
        WHEN 'apply' THEN json_insert(CASE WHEN top IN ('u', 'p') THEN json_remove(vals, '$[#-1]')
                                           ELSE json_remove(vals, '$[#-1]', '$[#-1]') END, '$[#]',
                                CASE WHEN res IS NULL THEN NULL
                                     WHEN res > 1.7976931348623157e308 THEN '9e999'
                                     WHEN res < -1.7976931348623157e308 THEN '-9e999'
                                     ELSE printf('%!.17g', res) END)
        ELSE vals END,
      CASE act
        WHEN 'push' THEN json_insert(ops, '$[#]', CASE WHEN expect = 1 AND c = '-' THEN 'u' WHEN expect = 1 AND c = '+' THEN 'p' ELSE c END)
        WHEN 'apply' THEN json_remove(ops, '$[#-1]')
        WHEN 'close' THEN json_remove(ops, '$[#-1]')
        ELSE ops END,
      CASE act WHEN 'flush' THEN 0 WHEN 'push' THEN 1 ELSE expect END,
      CASE WHEN act = 'push' AND (c = '^' OR expect = 1) THEN dep + 1
           WHEN act = 'apply' AND top IN ('u', 'p', '^') THEN dep - 1
           WHEN act = 'close' THEN dep - 1
           ELSE dep END,
      CASE
        WHEN act = 'syntax' THEN 'syntax'
        WHEN act = 'flush' AND num NOT GLOB '*[0-9]*' THEN 'syntax'
        WHEN act = 'flush' AND CAST(num AS REAL) > 1.7976931348623157e308 THEN 'math'  -- literal too big
        WHEN act = 'push' AND (c = '^' OR expect = 1) AND dep >= 100 THEN 'syntax'      -- nested too deep
        WHEN act = 'apply' AND top IN ('/', '%') AND r = 0 THEN 'division by zero'
        WHEN act = 'apply' AND top = '^' AND (res IS NULL OR abs(res) > 1.7976931348623157e308) THEN 'math'
      END,
      act = 'done',
      NULL, NULL, NULL, NULL, NULL, NULL
    FROM s WHERE phase = 2
  ),
-- Format like C printf("%.12g"): take 18+ exact digits, round to 12 half to even.
  results(n, err, x) AS (
    SELECT n, err, CAST(json_extract(vals, '$[0]') AS REAL)
    FROM s WHERE phase = 0 AND (done = 1 OR err IS NOT NULL)
    UNION ALL
    SELECT n, 'syntax', NULL FROM chk WHERE kind = 2
  ),
  f1(n, err, x, dg, ex) AS (
    SELECT n, err, x,
           substr(replace(substr(sci, 1, instr(sci, 'e') - 1), '.', '') || '00000000000000000000000000', 1, 26),
           CAST(substr(sci, instr(sci, 'e') + 1) AS INTEGER)
    FROM (SELECT n, err, x, printf('%!.25e', abs(x)) AS sci FROM results)
  ),
  f2(n, err, x, ex, hd) AS (
    SELECT n, err, x, ex,
           CAST(substr(dg, 1, 12) AS INTEGER)
             + (substr(dg, 13) > '50000000000000'
                OR (substr(dg, 13) = '50000000000000' AND CAST(substr(dg, 1, 12) AS INTEGER) % 2 = 1))
    FROM f1
  ),
  f3(n, err, x, ex, d) AS (
    SELECT n, err, x, ex + (hd >= 1000000000000),
           rtrim(CAST(CASE WHEN hd >= 1000000000000 THEN hd / 10 ELSE hd END AS TEXT), '0')
    FROM f2
  )
SELECT CASE
         WHEN err IS NOT NULL THEN 'Error: ' || err
         WHEN x IS NULL OR abs(x) > 1.7976931348623157e308 THEN 'Error: math'
         WHEN x = 0 THEN '0'
         ELSE CASE WHEN x < 0 THEN '-' ELSE '' END ||
           CASE
             WHEN ex < -4 OR ex >= 12 THEN
               substr(d, 1, 1) || CASE WHEN length(d) > 1 THEN '.' || substr(d, 2) ELSE '' END
               || 'e' || CASE WHEN ex < 0 THEN '-' ELSE '+' END || CASE WHEN abs(ex) < 10 THEN '0' ELSE '' END || abs(ex)
             WHEN ex < 0 THEN '0.' || substr('0000', 1, -ex - 1) || d
             WHEN length(d) <= ex + 1 THEN d || substr('000000000000', 1, ex + 1 - length(d))
             ELSE substr(d, 1, ex + 1) || '.' || substr(d, ex + 2)
           END
       END
FROM f3
ORDER BY n;
