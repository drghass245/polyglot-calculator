#!/usr/bin/env bash
# Basic calculator in pure Bash: REPL, or batch mode with --batch / piped stdin.
#
# Bash has only integer arithmetic, so this script brings its own numbers:
# a number is a signed digit string D and an exponent E (value = D * 10^E).
# Big integers are added/multiplied/divided in chunks with 64-bit shell arithmetic.
# Every result is computed exactly and then rounded to the nearest IEEE double, like a
# CPU does, so the results match real double arithmetic. ^ with a fractional exponent
# uses exp(y*ln(x)) by series at P decimal digits (MODE=dec) before that final rounding.

LC_ALL=C      # bytes, not characters: bad UTF-8 and non-ASCII digits must not confuse the patterns

P=40          # working precision of the series and of division (significant digits)
MODE=double   # double: round results to IEEE doubles; dec: keep P decimal digits
LN2_D= LN2_E= LN10_D= LN10_E=
declare -A POW2=([0]=1) POW5=([0]=1)

fail() { echo "Error: $1"; exit 0; }   # every line is evaluated in a subshell

# ---------- big unsigned integers (decimal digit strings) ----------

norm0() { local x="${1#"${1%%[!0]*}"}"; R=${x:-0}; }

bi_cmp() { # RC = -1 / 0 / 1 for normalized $1, $2
  if (( ${#1} != ${#2} )); then (( ${#1} < ${#2} )) && RC=-1 || RC=1
  elif [[ $1 == "$2" ]]; then RC=0
  elif [[ $1 < "$2" ]]; then RC=-1
  else RC=1; fi
}

bi_add() { # R = $1 + $2
  local a=$1 b=$2 r= c=0 x y t
  while [[ -n $a || -n $b ]]; do
    if (( ${#a} > 17 )); then x=${a:${#a}-17}; a=${a:0:${#a}-17}; else x=${a:-0}; a=; fi
    if (( ${#b} > 17 )); then y=${b:${#b}-17}; b=${b:0:${#b}-17}; else y=${b:-0}; b=; fi
    t=$(( 10#$x + 10#$y + c ))
    if (( t >= 100000000000000000 )); then c=1; t=$(( t - 100000000000000000 )); else c=0; fi
    printf -v t '%017d' "$t"
    r=$t$r
  done
  (( c )) && r=1$r
  norm0 "$r"
}

bi_sub() { # R = $1 - $2, requires $1 >= $2
  local a=$1 b=$2 r= c=0 x y t
  while [[ -n $a ]]; do
    if (( ${#a} > 17 )); then x=${a:${#a}-17}; a=${a:0:${#a}-17}; else x=$a; a=; fi
    if (( ${#b} > 17 )); then y=${b:${#b}-17}; b=${b:0:${#b}-17}; else y=${b:-0}; b=; fi
    t=$(( 10#$x - 10#$y - c ))
    if (( t < 0 )); then c=1; t=$(( t + 100000000000000000 )); else c=0; fi
    printf -v t '%017d' "$t"
    r=$t$r
  done
  norm0 "$r"
}

bi_mul() { # R = $1 * $2 (schoolbook on 9-digit limbs)
  local a=$1 b=$2 i j n m t carry r=
  if [[ $a == 0 || $b == 0 ]]; then R=0; return; fi
  local -a A=() B=() C=()
  while [[ -n $a ]]; do
    if (( ${#a} > 9 )); then A+=( $(( 10#${a:${#a}-9} )) ); a=${a:0:${#a}-9}; else A+=( $(( 10#$a )) ); a=; fi
  done
  while [[ -n $b ]]; do
    if (( ${#b} > 9 )); then B+=( $(( 10#${b:${#b}-9} )) ); b=${b:0:${#b}-9}; else B+=( $(( 10#$b )) ); b=; fi
  done
  n=${#A[@]} m=${#B[@]}
  for (( i = 0; i < n + m; i++ )); do C[i]=0; done
  for (( i = 0; i < n; i++ )); do
    carry=0
    for (( j = 0; j < m; j++ )); do
      t=$(( C[i+j] + A[i] * B[j] + carry ))
      C[i+j]=$(( t % 1000000000 )); carry=$(( t / 1000000000 ))
    done
    C[i+m]=$(( C[i+m] + carry ))
  done
  for (( i = n + m - 1; i >= 0; i-- )); do printf -v t '%09d' "${C[i]}"; r+=$t; done
  norm0 "$r"
}

bi_divmod() { # Q = $1 / $2, M = $1 % $2 (long division, $2 > 0)
  local a=$1 b=$2 q= r=0 k d
  for (( k = 0; k < ${#a}; k++ )); do
    if [[ $r == 0 ]]; then r=${a:k:1}; else r=$r${a:k:1}; fi
    d=0
    bi_cmp "$r" "$b"
    while (( RC >= 0 )); do bi_sub "$r" "$b"; r=$R; (( d++ )); bi_cmp "$r" "$b"; done
    q+=$d
  done
  norm0 "$q"; Q=$R; M=$r
}

zeros() { printf -v Z '%*s' "$1" ''; Z=${Z// /0}; }

# ---------- decimal numbers: D (signed digits) and E ----------

pow2() { # R = 2^$1 (cached)
  local k=$1 j
  if [[ -z ${POW2[$k]} ]]; then
    for (( j = k - 1; j > 0 && ${#POW2[$j]} == 0; j-- )); do :; done
    R=${POW2[$j]}
    for (( j++; j <= k; j++ )); do bi_add "$R" "$R"; POW2[$j]=$R; done
  fi
  R=${POW2[$k]}
}

pow5() { # R = 5^$1 (cached)
  local k=$1 j
  if [[ -z ${POW5[$k]} ]]; then
    for (( j = k - 1; j > 0 && ${#POW5[$j]} == 0; j-- )); do :; done
    R=${POW5[$j]}
    for (( j++; j <= k; j++ )); do bi_mul "$R" 5; POW5[$j]=$R; done
  fi
  R=${POW5[$k]}
}

dnorm() { # normalize the exact value D E, then round it (to a double, or to P digits)
  local s= d=$1 e=$2
  [[ $d == -* ]] && { s=-; d=${d#-}; }
  norm0 "$d"; d=$R
  if [[ $d == 0 ]]; then D=0 E=0; return; fi
  while [[ $d == *0 ]]; do d=${d%0}; (( e++ )); done
  case $MODE in
    dec) round_digits "$d" "$e" "$P" ;;
    exact) D=$d E=$e ;;
    *) round_double "$d" "$e" ;;
  esac
  D=$s$D
}

round_digits() { # D E = $1 * 10^$2 rounded to $3 significant digits, half to even
  local d=$1 e=$2 keep rest half
  if (( ${#d} > $3 )); then
    keep=${d:0:$3} rest=${d:$3}
    zeros $(( ${#rest} - 1 )); half=5$Z
    e=$(( e + ${#rest} ))
    if [[ $rest > $half ]] || { [[ $rest == "$half" ]] && (( 10#${keep: -1} % 2 == 1 )); }; then
      bi_add "$keep" 1; keep=$R
    fi
    d=$keep
    while [[ $d == *0 ]]; do d=${d%0}; (( e++ )); done
  fi
  D=$d E=$e
}

round_double() { # D E = nearest IEEE double to $1 * 10^$2 (positive), as an exact decimal
  local d=$1 e=$2 num den s n dd q r two53 two52
  if (( ${#d} + e > 310 )); then fail math; fi
  if (( ${#d} + e < -330 )); then D=0 E=0; return; fi
  if (( e >= 0 )); then zeros "$e"; num=$d$Z den=1; else num=$d; zeros $(( -e )); den=1$Z; fi
  pow2 53; two53=$R; pow2 52; two52=$R
  s=$(( 52 - (${#num} - ${#den}) * 332193 / 100000 ))      # first guess: q has ~53 bits
  while :; do
    (( s > 1074 )) && s=1074                                 # subnormal numbers
    if (( s >= 0 )); then pow2 "$s"; bi_mul "$num" "$R"; n=$R dd=$den
    else pow2 $(( -s )); bi_mul "$den" "$R"; n=$num dd=$R; fi
    bi_divmod "$n" "$dd"; q=$Q r=$M
    bi_cmp "$q" "$two53"; (( RC >= 0 )) && { (( s-- )); continue; }
    bi_cmp "$q" "$two52"; (( RC < 0 && s < 1074 )) && { (( s++ )); continue; }
    break
  done
  bi_add "$r" "$r"; bi_cmp "$R" "$dd"                         # round half to even
  if (( RC > 0 )) || { (( RC == 0 )) && (( 10#${q: -1} % 2 == 1 )); }; then bi_add "$q" 1; q=$R; fi
  bi_cmp "$q" "$two53"; (( RC >= 0 )) && { q=$two52; (( s-- )); }
  (( 52 - s > 1023 )) && fail math                            # overflow
  if [[ $q == 0 ]]; then D=0 E=0; return; fi
  if (( s > 0 )); then pow5 "$s"; bi_mul "$q" "$R"; d=$R e=$(( -s ))
  else pow2 $(( -s )); bi_mul "$q" "$R"; d=$R e=0; fi
  while [[ $d == *0 ]]; do d=${d%0}; (( e++ )); done
  D=$d E=$e
}

dadd() { # D E = ($1 $2) + ($3 $4)
  local da=$1 ea=$2 db=$3 eb=$4 sa= sb= ma mb e
  if [[ $da == 0 ]]; then dnorm "$db" "$eb"; return; fi
  if [[ $db == 0 ]]; then dnorm "$da" "$ea"; return; fi
  [[ $da == -* ]] && { sa=-; da=${da#-}; }
  [[ $db == -* ]] && { sb=-; db=${db#-}; }
  ma=$(( ${#da} + ea )) mb=$(( ${#db} + eb ))
  if (( ma - mb > P + 2 )); then dnorm "$sa${da}1" $(( ea - 1 )); return; fi   # tiny b only
  if (( mb - ma > P + 2 )); then dnorm "$sb${db}1" $(( eb - 1 )); return; fi   # decides ties
  (( ea < eb )) && e=$ea || e=$eb
  zeros $(( ea - e )); da=$da$Z
  zeros $(( eb - e )); db=$db$Z
  if [[ $sa == "$sb" ]]; then bi_add "$da" "$db"; dnorm "$sa$R" "$e"; return; fi
  bi_cmp "$da" "$db"
  if (( RC >= 0 )); then bi_sub "$da" "$db"; dnorm "$sa$R" "$e"
  else bi_sub "$db" "$da"; dnorm "$sb$R" "$e"; fi
}

dneg() { if [[ $1 == -* ]]; then R=${1#-}; elif [[ $1 == 0 ]]; then R=0; else R=-$1; fi; }

dsub() { dneg "$3"; dadd "$1" "$2" "$R" "$4"; }

dmul() {
  local da=$1 db=$3 s=
  [[ $da == -* ]] && { s=-; da=${da#-}; }
  [[ $db == -* ]] && { [[ $s == - ]] && s= || s=-; db=${db#-}; }
  bi_mul "$da" "$db"; dnorm "$s$R" $(( $2 + $4 ))
}

ddiv() { # quotient with P+3 digits plus a sticky digit for correct rounding
  local da=$1 db=$3 s= k
  [[ $da == -* ]] && { s=-; da=${da#-}; }
  [[ $db == -* ]] && { [[ $s == - ]] && s= || s=-; db=${db#-}; }
  k=$(( P + 3 - ${#da} + ${#db} )); (( k < 0 )) && k=0
  zeros "$k"
  bi_divmod "$da$Z" "$db"
  if [[ $M != 0 ]]; then dnorm "$s${Q}1" $(( $2 - $4 - k - 1 )); else dnorm "$s$Q" $(( $2 - $4 - k )); fi
}

dmod() { # exact remainder with the sign of the dividend
  local da=$1 ea=$2 db=$3 eb=$4 s= e
  [[ $da == -* ]] && { s=-; da=${da#-}; }
  db=${db#-}
  (( ea < eb )) && e=$ea || e=$eb
  zeros $(( ea - e )); da=$da$Z
  zeros $(( eb - e )); db=$db$Z
  bi_divmod "$da" "$db"
  dnorm "$s$M" "$e"
}

dsign() { [[ $1 == 0 ]] && RC=0 || { [[ $1 == -* ]] && RC=-1 || RC=1; }; }

dcmp() { dsub "$1" "$2" "$3" "$4"; dsign "$D"; }

dtoint() { # R = integer part of D E (small values only)
  local d=${1#-} e=$2 s=
  [[ $1 == -* ]] && s=-
  if (( e >= 0 )); then zeros "$e"; R=$s$d$Z
  elif (( -e >= ${#d} )); then R=0
  else R=$s${d:0:${#d}+e}; fi
  [[ $R == -0 ]] && R=0
}

# ---------- ln and exp by series ----------

atanh_series() { # D E = 2 * (z + z^3/3 + z^5/5 + ...) for small |z|
  local zd=$1 ze=$2 z2d z2e td te sd se k
  dmul "$zd" "$ze" "$zd" "$ze"; z2d=$D z2e=$E
  td=$zd te=$ze sd=$zd se=$ze
  for (( k = 3; ; k += 2 )); do
    dmul "$td" "$te" "$z2d" "$z2e"; td=$D te=$E
    [[ $td == 0 ]] && break
    ddiv "$td" "$te" "$k" 0
    (( ${#D} + E < ${#sd} + se - P - 2 )) && break
    dadd "$sd" "$se" "$D" "$E"; sd=$D se=$E
  done
  dmul "$sd" "$se" 2 0
}

ln_reduced() { # ln(m) for m in [1, 1.25]: z = (m-1)/(m+1)
  local md=$1 me=$2 ad ae
  dsub "$md" "$me" 1 0; ad=$D ae=$E
  dadd "$md" "$me" 1 0
  ddiv "$ad" "$ae" "$D" "$E"
  atanh_series "$D" "$E"
}

init_logs() {
  [[ -n $LN2_D ]] && return
  local MODE=dec
  ddiv 1 0 3 0; atanh_series "$D" "$E"; LN2_D=$D LN2_E=$E          # ln 2 = 2 atanh(1/3)
  ln_reduced 125 -2                                                # ln 10 = 3 ln 2 + ln 1.25
  local ld=$D le=$E
  dmul "$LN2_D" "$LN2_E" 3 0; dadd "$D" "$E" "$ld" "$le"; LN10_D=$D LN10_E=$E
}

dln() { # natural log of a positive number
  local d=$1 e=$2 md me k10 j=0 rd re MODE=dec
  init_logs
  k10=$(( e + ${#d} - 1 ))
  md=$d me=$(( 1 - ${#d} ))                      # m in [1, 10)
  while dcmp "$md" "$me" 125 -2; (( RC > 0 )); do
    dmul "$md" "$me" 5 -1; md=$D me=$E; (( j++ ))  # m / 2
  done
  ln_reduced "$md" "$me"; rd=$D re=$E
  dmul "$LN2_D" "$LN2_E" "$j" 0; dadd "$rd" "$re" "$D" "$E"; rd=$D re=$E
  dmul "$LN10_D" "$LN10_E" "$k10" 0; dadd "$rd" "$re" "$D" "$E"
}

dexp() { # e^y: y = k ln10 + r, e^r by Taylor on r/16, then squared 4 times
  local yd=$1 ye=$2 k rd re td te sd se n i MODE=dec
  init_logs
  ddiv "$yd" "$ye" "$LN10_D" "$LN10_E"
  dadd "$D" "$E" 5 -1; dtoint "$D" "$E"; k=$R        # round(y / ln10), y > 0 case
  [[ $yd == -* ]] && { ddiv "$yd" "$ye" "$LN10_D" "$LN10_E"; dsub "$D" "$E" 5 -1; dtoint "$D" "$E"; k=$R; }
  (( k > 400 )) && fail math
  (( k < -400 )) && { D=0 E=0; return; }
  dmul "$LN10_D" "$LN10_E" "$k" 0; dsub "$yd" "$ye" "$D" "$E"
  dmul "$D" "$E" 625 -4; rd=$D re=$E                 # r / 16
  td=1 te=0 sd=1 se=0
  for (( n = 1; ; n++ )); do
    dmul "$td" "$te" "$rd" "$re"; ddiv "$D" "$E" "$n" 0; td=$D te=$E
    [[ $td == 0 ]] && break
    (( ${#td} + te < -P - 2 )) && break
    dadd "$sd" "$se" "$td" "$te"; sd=$D se=$E
  done
  for i in 1 2 3 4; do dmul "$sd" "$se" "$sd" "$se"; sd=$D se=$E; done
  dnorm "$sd" $(( se + k ))
}

dpow() { # D E = (b) ^ (e)
  local bd=$1 be=$2 ed=$3 ee=$4 n rd=1 re=0 sd se neg=
  if [[ $ed == 0 ]]; then D=1 E=0; return; fi
  if [[ $bd == 0 ]]; then [[ $ed == -* ]] && fail math; D=0 E=0; return; fi
  if (( ee >= 0 )) && (( ${#ed} + ee <= 6 )); then        # integer exponent
    dtoint "$ed" "$ee"; n=${R#-}
    if (( n * ${#bd} <= 4000 )); then                     # exact power, rounded once
      local MODE=exact
      sd=$bd se=$be
      while (( n > 0 )); do
        (( n % 2 )) && { dmul "$rd" "$re" "$sd" "$se"; rd=$D re=$E; }
        n=$(( n / 2 ))
        (( n > 0 )) && { dmul "$sd" "$se" "$sd" "$se"; sd=$D se=$E; }
      done
      MODE=double
      if [[ $ed == -* ]]; then ddiv 1 0 "$rd" "$re"; else dnorm "$rd" "$re"; fi
      return
    fi
  fi
  [[ $bd == -* ]] && fail math                            # would be a complex number
  local MODE=dec
  dln "$bd" "$be"; dmul "$D" "$E" "$ed" "$ee"; dexp "$D" "$E"
  MODE=double; dnorm "$D" "$E"
}

# ---------- output like C printf("%.12g") ----------

format12() {
  local d=$1 e=$2 s= ex t
  [[ $d == 0 ]] && { echo 0; return; }
  [[ $d == -* ]] && { s=-; d=${d#-}; }
  local P=12 MODE=dec; dnorm "$d" "$e"; d=$D e=$E
  ex=$(( ${#d} - 1 + e ))
  if (( ex < -4 || ex >= 12 )); then
    t=${d:0:1}; (( ${#d} > 1 )) && t+=.${d:1}
    printf '%s%se%s%02d\n' "$s" "$t" "$( (( ex < 0 )) && echo - || echo + )" "${ex#-}"
  elif (( ex < 0 )); then zeros $(( -ex - 1 )); echo "${s}0.$Z$d"
  elif (( ${#d} <= ex + 1 )); then zeros $(( ex + 1 - ${#d} )); echo "$s$d$Z"
  else echo "$s${d:0:ex+1}.${d:ex+1}"; fi
}

# ---------- parser ----------

tokenize() {
  local s=$1 i=0 n=${#1} c t
  T=()
  while (( i < n )); do
    c=${s:i:1}
    if [[ $c == [" "$'\t'] ]]; then (( i++ )); continue; fi
    if [[ $c == [0-9] || ( $c == . && ${s:i+1:1} == [0-9] ) ]]; then
      t=
      while [[ ${s:i:1} == [0-9] ]]; do t+=${s:i:1}; (( i++ )); done
      [[ ${s:i:1} == . ]] && { t+=.; (( i++ )); }
      while [[ ${s:i:1} == [0-9] ]]; do t+=${s:i:1}; (( i++ )); done
      T+=( "$t" )
    else
      T+=( "$c" ); (( i++ ))
    fi
  done
}

expr_() { # + -
  local ld le op
  term; ld=$D le=$E
  while [[ ${T[pos]} == [+-] ]]; do
    op=${T[pos]}; (( pos++ ))
    term
    if [[ $op == + ]]; then dadd "$ld" "$le" "$D" "$E"; else dsub "$ld" "$le" "$D" "$E"; fi
    ld=$D le=$E
  done
  D=$ld E=$le
}

term() { # * / %
  local ld le op
  unary; ld=$D le=$E
  while [[ ${T[pos]} == [*/%] ]]; do
    op=${T[pos]}; (( pos++ ))
    unary
    case $op in
      '*') dmul "$ld" "$le" "$D" "$E" ;;
      /)   [[ $D == 0 ]] && fail "division by zero"; ddiv "$ld" "$le" "$D" "$E" ;;
      %)   [[ $D == 0 ]] && fail "division by zero"; dmod "$ld" "$le" "$D" "$E" ;;
    esac
    ld=$D le=$E
  done
  D=$ld E=$le
}

nest() { (( depth += $1, depth > 100 )) && fail syntax; }   # too deep nesting is a syntax error

unary() { # - +
  if [[ ${T[pos]} == - ]]; then (( pos++ )); nest 1; unary; nest -1; dneg "$D"; D=$R; return; fi
  if [[ ${T[pos]} == + ]]; then (( pos++ )); nest 1; unary; nest -1; return; fi
  power
}

power() { # ^ (right-associative)
  local bd be
  primary; bd=$D be=$E
  if [[ ${T[pos]} == ^ ]]; then (( pos++ )); nest 1; unary; nest -1; dpow "$bd" "$be" "$D" "$E"; fi
}

primary() {
  local t=${T[pos]} ip fp
  if [[ $t == '(' ]]; then
    (( pos++ )); nest 1; expr_
    [[ ${T[pos]} == ')' ]] || fail syntax
    (( pos++ )); nest -1; return
  fi
  if [[ $t =~ ^([0-9]+\.?[0-9]*|\.[0-9]+)$ ]]; then
    (( pos++ ))
    ip=${t%%.*}; fp=; [[ $t == *.* ]] && fp=${t#*.}
    dnorm "${ip}${fp}" $(( -${#fp} )); return
  fi
  fail syntax
}

evaluate() {
  # only ASCII digits, + - * / % ^ ( ) . space and tab; at most 1000 bytes
  (( ${#1} > 1000 )) && fail syntax
  [[ -n ${1//[0-9+\/%^().*" "$'\t'-]/} ]] && fail syntax
  tokenize "$1"; pos=0; depth=0
  expr_
  (( pos < ${#T[@]} )) && fail syntax
  format12 "$D" "$E"
}

# ---------- main loop ----------

interactive=0
[[ -t 0 && " $* " != *" --batch "* ]] && interactive=1
(( interactive )) && printf 'Calculator (Bash). Type an expression, q to quit.\n> '

# Handle one input line (without its newline).
do_line() {
  local line=${1%$'\r'} w
  w=${line//[" "$'\t']/}
  (( interactive )) && [[ $w == q || $w == quit || $w == exit ]] && return 1
  [[ -n $w ]] && ( evaluate "$line" )
  (( interactive )) && printf '> '
  return 0
}

if (( interactive )); then
  while IFS= read -r line || [[ -n $line ]]; do do_line "$line" || break; done
else
  # read drops NUL bytes, so read NUL-separated pieces and turn each NUL into \001, a byte
  # that is not allowed (a line with a NUL is then a syntax error like any other bad byte).
  all=
  while IFS= read -r -d '' piece; do all+=$piece$'\001'; done
  all+=$piece
  while IFS= read -r line || [[ -n $line ]]; do do_line "$line"; done <<< "$all"
fi
exit 0
