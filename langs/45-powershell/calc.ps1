# Basic calculator: REPL, or batch mode with --batch / piped stdin.
param([switch]$batch)

class Parser {
    [string[]]$Tokens
    [int]$Pos = 0
    [int]$Depth = 0
    [string]$Err = ''   # first error; errors are not thrown because unwinding 100 nested calls overflows the stack

    Parser([string]$text) {
        $this.Tokens = @([regex]::Matches($text, '[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]') | ForEach-Object { $_.Value })
    }

    [string] Peek() { if ($this.Pos -lt $this.Tokens.Count) { return $this.Tokens[$this.Pos] } return '' }
    # Record the first error and stop reading tokens, so every open call returns quickly.
    Fail([string]$msg) {
        if (-not $this.Err) { $this.Err = $msg }
        $this.Pos = $this.Tokens.Count
    }
    Nest([int]$step) {
        $this.Depth += $step
        if ($this.Depth -gt 100) { $this.Fail('syntax') }   # too deeply nested
    }
    [string] Take() { $t = $this.Peek(); $this.Pos++; return $t }

    [double] Expr() {   # + -
        $v = $this.Term()
        while ($this.Peek() -in '+', '-') {
            if ($this.Take() -eq '+') { $v += $this.Term() } else { $v -= $this.Term() }
        }
        return $v
    }

    [double] Term() {   # * / %
        $v = $this.Unary()
        while ($this.Peek() -in '*', '/', '%') {
            $op = $this.Take()
            $r = $this.Unary()
            if ($op -eq '*') { $v *= $r }
            elseif ($r -eq 0) { $this.Fail('division by zero') }
            elseif ($op -eq '/') { $v /= $r }
            else { $v = $v % $r }   # .NET % on doubles has the sign of the dividend, like fmod
        }
        return $v
    }

    [double] Unary() {  # - +
        if ($this.Peek() -in '-', '+') {
            $sign = $this.Take()
            $this.Nest(1)
            $v = $this.Unary()
            $this.Nest(-1)
            if ($sign -eq '-') { return -$v } else { return $v }
        }
        return $this.Power()
    }

    [double] Power() {  # ^ (right-associative)
        $b = $this.Primary()
        if ($this.Peek() -ne '^') { return $b }
        $this.Take() | Out-Null
        $this.Nest(1)
        $e = $this.Unary()
        $this.Nest(-1)
        $r = [Math]::Pow($b, $e)
        if (-not [double]::IsFinite($r)) { $this.Fail('math') }
        return $r
    }

    [double] Primary() {
        $t = $this.Take()
        if ($t -eq '(') {
            $this.Nest(1)
            $v = $this.Expr()
            if ($this.Take() -ne ')') { $this.Fail('syntax') }
            $this.Nest(-1)
            return $v
        }
        if ($t -match '^([0-9]+\.?[0-9]*|\.[0-9]+)$') {
            $v = [double]::Parse($t, [Globalization.CultureInfo]::InvariantCulture)
            if ([double]::IsInfinity($v)) { $this.Fail('math') }   # too big for a double
            return $v
        }
        $this.Fail('syntax')
        return 0
    }
}

# same output as C printf("%.12g")
function Format12([double]$v) {
    if ($v -eq 0) { return '0' }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $s = $v.ToString('E11', $inv)            # d.dddddddddddE+ddd
    $e = $s.IndexOf('E')
    $exp = [int]::Parse($s.Substring($e + 1), $inv)
    if ($exp -lt -4 -or $exp -ge 12) {
        $sign = if ($exp -lt 0) { '-' } else { '+' }
        return $s.Substring(0, $e).TrimEnd('0').TrimEnd('.') + 'e' + $sign + [Math]::Abs($exp).ToString('00')
    }
    $f = $v.ToString('F' + (11 - $exp), $inv)
    if ($f.Contains('.')) { $f = $f.TrimEnd('0').TrimEnd('.') }
    return $f
}

function Evaluate([string]$line) {
    # Only ASCII digits, + - * / % ^ ( ) . space and tab are allowed; at most 1000 bytes.
    if ($line.Length -gt 1000 -or $line -match '[^0-9+*/%^(). \t-]') { return 'Error: syntax' }
    $p = [Parser]::new($line)
    $v = $p.Expr()
    if ($p.Pos -lt $p.Tokens.Count) { $p.Fail('syntax') }
    if (-not [double]::IsFinite($v)) { $p.Fail('math') }
    if ($p.Err) { return 'Error: ' + $p.Err }
    return Format12 $v
}

# One line as a string with one char per byte (Latin-1), so bad UTF-8 cannot cause errors.
# The newline and one trailing \r are dropped; bytes past 1001 are counted but not kept.
function ReadLine {
    $sb = [Text.StringBuilder]::new()
    $n = 0
    while (($c = $reader.Read()) -ge 0 -and $c -ne 10) {
        if (++$n -le 1001) { [void]$sb.Append([char]$c) }
    }
    if ($c -lt 0 -and $n -eq 0) { return $null }
    if ($n -le 1001 -and $sb.Length -gt 0 -and $sb[$sb.Length - 1] -eq "`r") { $sb.Length-- }
    if ($n -gt 1001) { return 'x' * 1001 }
    return $sb.ToString()
}

$reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.Encoding]::Latin1)
$interactive = -not $batch -and -not [Console]::IsInputRedirected
if ($interactive) { [Console]::Write("Calculator (PowerShell). Type an expression, q to quit.`n> ") }
while ($null -ne ($line = ReadLine)) {
    $w = $line.Trim(" `t")
    if ($interactive -and $w -in 'q', 'quit', 'exit') { break }
    if ($w.Length -gt 0) { [Console]::Out.Write((Evaluate $line) + "`n") }
    if ($interactive) { [Console]::Write('> ') }
}
