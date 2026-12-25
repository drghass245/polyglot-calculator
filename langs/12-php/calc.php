<?php
// Basic calculator: REPL, or batch mode with --batch / piped stdin.

class CalcError extends Exception {}

const MAX_LEN = 1000;  // longer lines are a syntax error
const MAX_DEPTH = 100; // deeper nesting of ( unary-signs ^ is a syntax error

function evaluate(string $text): string
{
    if (strlen($text) > MAX_LEN || !preg_match('/^[0-9+\-*\/%^(). \t]*$/D', $text)) return 'Error: syntax';
    preg_match_all('/[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/', $text, $m);
    $tokens = $m[0];
    $pos = 0;
    $depth = 0;
    $nest = function ($step) use (&$depth) {
        $depth += $step;
        if ($depth > MAX_DEPTH) throw new CalcError('syntax');
    };
    $peek = function () use (&$tokens, &$pos) { return $tokens[$pos] ?? ''; };
    $take = function () use (&$tokens, &$pos) { return $tokens[$pos++] ?? ''; };

    $expr = $term = $unary = $power = $primary = null;
    $expr = function () use (&$term, $peek, $take) { // + -
        $v = $term();
        while (in_array($peek(), ['+', '-'], true)) {
            $v = $take() === '+' ? $v + $term() : $v - $term();
        }
        return $v;
    };
    $term = function () use (&$unary, $peek, $take) { // * / %
        $v = $unary();
        while (in_array($peek(), ['*', '/', '%'], true)) {
            $op = $take();
            $r = $unary();
            if ($op === '*') $v *= $r;
            elseif ($r == 0) throw new CalcError('division by zero');
            elseif ($op === '/') $v /= $r;
            else $v = fmod($v, $r);
        }
        return $v;
    };
    $unary = function () use (&$unary, &$power, $peek, $take, $nest) { // - +
        if ($peek() === '-' || $peek() === '+') {
            $sign = $take();
            $nest(1);
            $v = $unary();
            $nest(-1);
            return $sign === '-' ? -$v : $v;
        }
        return $power();
    };
    $power = function () use (&$primary, &$unary, $peek, $take, $nest) { // ^ (right-associative)
        $base = $primary();
        if ($peek() !== '^') return $base;
        $take();
        $nest(1);
        $exp = $unary();
        $nest(-1);
        $r = pow($base, $exp);
        if (!is_finite($r)) throw new CalcError('math');
        return $r;
    };
    $primary = function () use (&$expr, $take, $nest) {
        $t = $take();
        if ($t === '(') {
            $nest(1);
            $v = $expr();
            if ($take() !== ')') throw new CalcError('syntax');
            $nest(-1);
            return $v;
        }
        if (preg_match('/^([0-9]+\.?[0-9]*|\.[0-9]+)$/D', $t)) {
            $v = (float)$t;
            if (is_infinite($v)) throw new CalcError('math'); // too big for a double
            return $v;
        }
        throw new CalcError('syntax');
    };

    try {
        $v = (float)$expr();
        if ($pos < count($tokens)) throw new CalcError('syntax');
        if (!is_finite($v)) throw new CalcError('math');
        return format($v);
    } catch (CalcError $e) {
        return 'Error: ' . $e->getMessage();
    }
}

// Same output as C printf("%.12g").
function format(float $v): string
{
    if ($v == 0) return '0';
    [$mant, $exp] = explode('e', sprintf('%.11e', $v)); // d.ddddddddddde+X
    $exp = (int)$exp;
    if ($exp < -4 || $exp >= 12) {
        return rtrim(rtrim($mant, '0'), '.') . 'e' . ($exp < 0 ? '-' : '+') . sprintf('%02d', abs($exp));
    }
    $s = sprintf('%.' . (11 - $exp) . 'f', $v);
    return str_contains($s, '.') ? rtrim(rtrim($s, '0'), '.') : $s;
}

$interactive = stream_isatty(STDIN) && !in_array('--batch', $argv, true);
if ($interactive) echo "Calculator (PHP). Type an expression, q to quit.\n> ";
while (($line = fgets(STDIN)) !== false) {
    $line = rtrim($line, "\n");
    if (substr($line, -1) === "\r") $line = substr($line, 0, -1);
    if ($interactive && in_array(trim($line), ['q', 'quit', 'exit'], true)) break;
    if (trim($line, " \t") !== '') echo evaluate($line), "\n";
    if ($interactive) echo '> ';
}
