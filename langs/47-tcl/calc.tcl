# Basic calculator: REPL, or batch mode with --batch / piped stdin.

set MAX_LEN 1000    ;# longer lines are a syntax error
set MAX_DEPTH 100   ;# deeper nesting of ( unary-signs ^ is a syntax error
set depth 0

proc nest {step} {
    global depth MAX_DEPTH
    incr depth $step
    if {$depth > $MAX_DEPTH} { fail syntax }
}

proc fail {msg} { return -code error -errorcode CALC $msg }

proc peek {} {
    global tokens pos
    # not through expr: it would turn the token "0.00001" into the number 1e-05
    if {$pos < [llength $tokens]} { return [lindex $tokens $pos] }
    return ""
}

proc take {} {
    global pos
    set t [peek]
    incr pos
    return $t
}

proc expr_ {} {                       ;# + -
    set v [term]
    while {[peek] in {+ -}} {
        if {[take] eq "+"} { set v [expr {$v + [term]}] } else { set v [expr {$v - [term]}] }
    }
    return $v
}

proc term {} {                        ;# * / %
    set v [unary]
    while {[peek] in {* / %}} {
        set op [take]
        set r [unary]
        if {$op eq "*"} {
            set v [expr {$v * $r}]
        } elseif {$r == 0} {
            fail "division by zero"
        } elseif {$op eq "/"} {
            set v [expr {$v / $r}]
        } else {
            set v [expr {fmod($v, $r)}]   ;# sign of the dividend
        }
    }
    return $v
}

proc unary {} {                       ;# - +
    if {[peek] in {- +}} {
        set sign [take]
        nest 1
        set v [unary]
        nest -1
        if {$sign eq "-"} { return [expr {-$v}] }
        return $v
    }
    return [power]
}

proc power {} {                       ;# ^ (right-associative)
    set b [primary]
    if {[peek] ne "^"} { return $b }
    take
    nest 1
    set e [unary]
    nest -1
    if {[catch {expr {pow($b, $e)}} r]} { fail math }
    if {![finite $r]} { fail math }
    return $r
}

proc primary {} {
    set t [take]
    if {$t eq "("} {
        nest 1
        set v [expr_]
        if {[take] ne ")"} { fail syntax }
        nest -1
        return $v
    }
    if {[regexp {^([0-9]+\.?[0-9]*|\.[0-9]+)$} $t]} {
        if {[string index $t end] eq "."} { append t 0 }
        if {[string index $t 0] eq "."} { set t 0$t }
        set v [expr {double($t)}]
        if {![finite $v]} { fail math }   ;# too big for a double
        return $v
    }
    fail syntax
}

proc finite {v} { return [expr {$v == $v && abs($v) <= 1.7976931348623157e308}] }

proc evaluate {line} {
    global tokens pos depth MAX_LEN
    if {[string length $line] > $MAX_LEN || [regexp {[^0-9+*/%^().\t -]} $line]} { return "Error: syntax" }
    set tokens [regexp -all -inline {[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]} $line]
    set pos 0
    set depth 0
    if {[catch {
        set v [expr_]
        if {$pos < [llength $tokens]} { fail syntax }
        if {![finite $v]} { fail math }
    } msg opts]} {
        if {[dict get $opts -errorcode] eq "CALC"} { return "Error: $msg" }
        return "Error: math"          ;# floating-point overflow inside expr
    }
    return [format %.12g [expr {$v + 0.0}]]   ;# + 0.0 turns -0 into 0
}

set interactive [expr {"--batch" ni $argv}]
fconfigure stdout -buffering line
if {$interactive} { puts -nonewline "Calculator (Tcl). Type an expression, q to quit.\n> "; flush stdout }
fconfigure stdin -translation binary -encoding iso8859-1   ;# read bytes
while {[gets stdin line] >= 0} {
    if {[string index $line end] eq "\r"} { set line [string range $line 0 end-1] }
    set w [string trim $line " \t"]
    if {$interactive && $w in {q quit exit}} break
    if {$w ne ""} { puts [evaluate $line] }
    if {$interactive} { puts -nonewline "> "; flush stdout }
}
