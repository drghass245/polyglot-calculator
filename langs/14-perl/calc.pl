#!/usr/bin/env perl
# Basic calculator: REPL, or batch mode with --batch / piped stdin.
use strict;
use warnings;
no warnings 'recursion';   # depth up to 100 is allowed; Perl warns from 100 calls on
use POSIX qw(fmod);

use constant { MAX_LEN => 1000, MAX_DEPTH => 100 };   # limits: longer / deeper is a syntax error

my (@tok, $pos, $depth);

sub peek { $pos < @tok ? $tok[$pos] : '' }
sub take { my $t = peek(); $pos++; $t }
sub nest { $depth += shift; die "syntax\n" if $depth > MAX_DEPTH }
sub finite { my $v = shift; $v == $v && $v != 9**9**9 && $v != -9**9**9 }

sub expr {    # + -
    my $v = term();
    while (peek() eq '+' || peek() eq '-') {
        $v = take() eq '+' ? $v + term() : $v - term();
    }
    $v;
}

sub term {    # * / %
    my $v = unary();
    while (peek() =~ m{^[*/%]$}) {
        my $op = take();
        my $r  = unary();
        if    ($op eq '*') { $v *= $r }
        elsif ($r == 0)    { die "division by zero\n" }
        elsif ($op eq '/') { $v /= $r }
        else               { $v = fmod($v, $r) }
    }
    $v;
}

sub unary {    # - +
    if (peek() eq '-' || peek() eq '+') {
        my $sign = take();
        nest(1);
        my $v = unary();
        nest(-1);
        return $sign eq '-' ? -$v : $v;
    }
    power();
}

sub power {    # ^ (right-associative)
    my $base = primary();
    return $base unless peek() eq '^';
    take();
    nest(1);
    my $exp = unary();
    nest(-1);
    my $r = $base**$exp;
    die "math\n" unless finite($r);
    $r;
}

sub primary {
    my $t = take();
    if ($t eq '(') {
        nest(1);
        my $v = expr();
        die "syntax\n" unless take() eq ')';
        nest(-1);
        return $v;
    }
    if ($t =~ /^([0-9]+\.?[0-9]*|\.[0-9]+)\z/) {
        my $v = $t + 0;
        die "math\n" unless finite($v);    # too big for a double
        return $v;
    }
    die "syntax\n";
}

sub evaluate {
    my $text = shift;
    return 'Error: syntax' if length($text) > MAX_LEN || $text !~ /^[0-9+\-*\/%^(). \t]*\z/;
    @tok = $text =~ /[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/g;
    $pos = 0;
    $depth = 0;
    my $v = eval {
        my $v = expr();
        die "syntax\n" if $pos < @tok;
        die "math\n" unless finite($v);
        $v;
    };
    if ($@) { chomp(my $e = $@); return "Error: $e" }
    sprintf '%.12g', $v + 0;    # + 0 turns -0 into 0
}

my $interactive = -t STDIN && !grep { $_ eq '--batch' } @ARGV;
$| = 1;
print "Calculator (Perl). Type an expression, q to quit.\n> " if $interactive;
binmode STDIN;    # read bytes
while (my $line = <STDIN>) {
    $line =~ s/\n\z//;
    $line =~ s/\r\z//;
    last if $interactive && $line =~ /^\s*(q|quit|exit)\s*$/;
    print evaluate($line), "\n" if $line =~ /[^ \t]/;
    print '> ' if $interactive;
}
