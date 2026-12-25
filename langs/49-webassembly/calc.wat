;; Basic calculator in hand-written WebAssembly text (WAT), run by a WASI runtime (wasmtime).
;; REPL, or batch mode with --batch / non-terminal stdin.
;; WebAssembly has no pow, ln, exp or fmod: they are written here; the output digits are
;; exact, produced with a small big-number type (base 10^9 limbs) in linear memory.
(module
  (import "wasi_snapshot_preview1" "fd_read" (func $fd_read (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_write" (func $fd_write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_fdstat_get" (func $fd_fdstat_get (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "args_sizes_get" (func $args_sizes_get (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "args_get" (func $args_get (param i32 i32) (result i32)))

  (memory (export "memory") 4)

  ;; memory map
  ;;     0  iov / scratch        512  argv pointers      1024  output text
  ;;  2048  big-number limbs    4096  decimal digits     8192  input buffer (64 KiB)
  ;; 80000  argument strings
  (data (i32.const 300) "Calculator (WebAssembly). Type an expression, q to quit.\n")
  (data (i32.const 380) "> ")
  (data (i32.const 384) "Error: syntax")
  (data (i32.const 400) "Error: division by zero")
  (data (i32.const 432) "Error: math")
  (data (i32.const 448) "--batch")
  (data (i32.const 456) "\n")

  (global $in_start (mut i32) (i32.const 0))
  (global $in_end (mut i32) (i32.const 0))
  (global $p (mut i32) (i32.const 0))       ;; parser position (absolute address)
  (global $err (mut i32) (i32.const 0))     ;; 0 ok, 1 syntax, 2 division by zero, 3 math
  (global $out (mut i32) (i32.const 1024))  ;; output write pointer
  (global $bn (mut i32) (i32.const 0))      ;; number of big-number limbs
  (global $depth (mut i32) (i32.const 0))   ;; nesting depth: ( unary-signs ^ being parsed
  (global $line_len (mut i32) (i32.const 0)) ;; length of the line read_line returned (65536 = too long)
  (global $toolong (mut i32) (i32.const 0)) ;; skipping a line that does not fit in the buffer:
                                            ;; 1 = only spaces/tabs so far, 2 = something else seen

  (global $INBUF i32 (i32.const 8192))
  (global $INSIZE i32 (i32.const 65535))
  (global $LN2 f64 (f64.const 0.6931471805599453))
  (global $MAXD f64 (f64.const 1.7976931348623157e308))

  ;; ---------- I/O ----------

  (func $write (param $ptr i32) (param $len i32)
    (i32.store (i32.const 0) (local.get $ptr))
    (i32.store (i32.const 4) (local.get $len))
    (drop (call $fd_write (i32.const 1) (i32.const 0) (i32.const 1) (i32.const 8))))

  ;; sets toolong to 2 if [from, to) has a byte other than space and tab
  (func $mark_nonblank (param $from i32) (param $to i32)
    (local $c i32)
    (loop $l
      (if (i32.lt_u (local.get $from) (local.get $to))
        (then
          (local.set $c (i32.load8_u (local.get $from)))
          (local.set $from (i32.add (local.get $from) (i32.const 1)))
          (if (i32.and (i32.ne (local.get $c) (i32.const 32)) (i32.ne (local.get $c) (i32.const 9)))
            (then (global.set $toolong (i32.const 2)))
            (else (br $l)))))))

  ;; last piece [from, to) of a line that did not fit in the buffer: it comes back as an empty
  ;; line if it was all spaces/tabs (a final CR does not count), else as a too long line
  (func $end_long (param $from i32) (param $to i32) (result i32)
    (if (i32.and (i32.gt_u (local.get $to) (local.get $from))
                 (i32.eq (i32.load8_u (i32.sub (local.get $to) (i32.const 1))) (i32.const 13)))
      (then (local.set $to (i32.sub (local.get $to) (i32.const 1)))))
    (call $mark_nonblank (local.get $from) (local.get $to))
    (global.set $line_len (select (i32.const 0) (i32.const 65536) (i32.eq (global.get $toolong) (i32.const 1))))
    (global.set $toolong (i32.const 0))
    (i32.store8 (global.get $INBUF) (i32.const 0))
    (global.get $INBUF))

  ;; returns the address of the next line (newline replaced by 0), or -1 at end of input;
  ;; its length is left in $line_len
  (func $read_line (result i32)
    (local $i i32) (local $start i32) (local $n i32)
    (loop $again
      ;; look for a newline in [start, end)
      (local.set $i (global.get $in_start))
      (block $not_found
        (loop $scan
          (br_if $not_found (i32.ge_u (local.get $i) (global.get $in_end)))
          (if (i32.eq (i32.load8_u (i32.add (global.get $INBUF) (local.get $i))) (i32.const 10))
            (then
              (i32.store8 (i32.add (global.get $INBUF) (local.get $i)) (i32.const 0))
              (local.set $start (global.get $in_start))
              (global.set $in_start (i32.add (local.get $i) (i32.const 1)))
              (global.set $line_len (i32.sub (local.get $i) (local.get $start)))
              (if (global.get $toolong)
                (then (return (call $end_long (i32.add (global.get $INBUF) (local.get $start))
                                              (i32.add (global.get $INBUF) (local.get $i))))))
              (return (i32.add (global.get $INBUF) (local.get $start)))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (br $scan)))
      ;; move the unfinished line to the start of the buffer
      (if (i32.and (i32.eqz (global.get $toolong)) (i32.gt_u (global.get $in_start) (i32.const 0)))
        (then
          (memory.copy (global.get $INBUF)
                       (i32.add (global.get $INBUF) (global.get $in_start))
                       (i32.sub (global.get $in_end) (global.get $in_start)))
          (global.set $in_end (i32.sub (global.get $in_end) (global.get $in_start)))
          (global.set $in_start (i32.const 0))))
      ;; a line that fills the whole buffer is too long: drop what we have, keep skipping
      (if (i32.ge_u (global.get $in_end) (global.get $INSIZE)) (then (global.set $toolong (i32.const 1))))
      (if (global.get $toolong)
        (then
          (call $mark_nonblank (i32.add (global.get $INBUF) (global.get $in_start))
                               (i32.add (global.get $INBUF) (global.get $in_end)))
          (global.set $in_start (i32.const 0))
          (global.set $in_end (i32.const 0))))
      ;; read more
      (if (i32.lt_u (global.get $in_end) (global.get $INSIZE))
        (then
          (i32.store (i32.const 0) (i32.add (global.get $INBUF) (global.get $in_end)))
          (i32.store (i32.const 4) (i32.sub (global.get $INSIZE) (global.get $in_end)))
          (drop (call $fd_read (i32.const 0) (i32.const 0) (i32.const 1) (i32.const 8)))
          (local.set $n (i32.load (i32.const 8)))
          (if (i32.gt_s (local.get $n) (i32.const 0))
            (then (global.set $in_end (i32.add (global.get $in_end) (local.get $n))) (br $again)))))
      ;; end of input: return the last unterminated line, if any
      (if (global.get $toolong)
        (then (return (call $end_long (global.get $INBUF) (i32.add (global.get $INBUF) (global.get $in_end))))))
      (if (i32.gt_u (global.get $in_end) (global.get $in_start))
        (then
          (i32.store8 (i32.add (global.get $INBUF) (global.get $in_end)) (i32.const 0))
          (global.set $line_len (i32.sub (global.get $in_end) (global.get $in_start)))
          (local.set $start (global.get $in_start))
          (global.set $in_start (global.get $in_end))
          (return (i32.add (global.get $INBUF) (local.get $start))))))
    (i32.const -1))

  ;; ---------- parser ----------

  (func $set_err (param $code i32)
    (if (i32.eqz (global.get $err)) (then (global.set $err (local.get $code)))))

  (func $is_space (param $c i32) (result i32)
    (i32.or (i32.or (i32.eq (local.get $c) (i32.const 32)) (i32.eq (local.get $c) (i32.const 9)))
            (i32.eq (local.get $c) (i32.const 13))))

  (func $is_digit (param $c i32) (result i32)
    (i32.lt_u (i32.sub (local.get $c) (i32.const 48)) (i32.const 10)))

  (func $peek (result i32)
    (loop $skip
      (if (call $is_space (i32.load8_u (global.get $p)))
        (then (global.set $p (i32.add (global.get $p) (i32.const 1))) (br $skip))))
    (i32.load8_u (global.get $p)))

  (func $nest (param $step i32)             ;; one level deeper (or back up); too deep is a syntax error
    (global.set $depth (i32.add (global.get $depth) (local.get $step)))
    (if (i32.gt_s (global.get $depth) (i32.const 100)) (then (call $set_err (i32.const 1)))))

  (func $finite (param $x f64) (result i32)
    (f64.le (f64.abs (local.get $x)) (global.get $MAXD)))   ;; false for inf and nan

  (func $expr (result f64)                  ;; + -
    (local $v f64) (local $c i32)
    (local.set $v (call $term))
    (block $done
      (loop $more
        (br_if $done (global.get $err))
        (local.set $c (call $peek))
        (br_if $done (i32.and (i32.ne (local.get $c) (i32.const 43)) (i32.ne (local.get $c) (i32.const 45))))
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (if (i32.eq (local.get $c) (i32.const 43))
          (then (local.set $v (f64.add (local.get $v) (call $term))))
          (else (local.set $v (f64.sub (local.get $v) (call $term)))))
        (br $more)))
    (local.get $v))

  (func $term (result f64)                  ;; * / %
    (local $v f64) (local $r f64) (local $c i32)
    (local.set $v (call $unary))
    (block $done
      (loop $more
        (br_if $done (global.get $err))
        (local.set $c (call $peek))
        (br_if $done (i32.and (i32.and (i32.ne (local.get $c) (i32.const 42)) (i32.ne (local.get $c) (i32.const 47)))
                              (i32.ne (local.get $c) (i32.const 37))))
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (local.set $r (call $unary))
        (br_if $done (global.get $err))
        (if (i32.eq (local.get $c) (i32.const 42))
          (then (local.set $v (f64.mul (local.get $v) (local.get $r))))
          (else
            (if (f64.eq (local.get $r) (f64.const 0))
              (then (call $set_err (i32.const 2)) (br $done)))
            (if (i32.eq (local.get $c) (i32.const 47))
              (then (local.set $v (f64.div (local.get $v) (local.get $r))))
              (else (local.set $v (call $fmod (local.get $v) (local.get $r)))))))
        (br $more)))
    (local.get $v))

  (func $unary (result f64)                 ;; - +
    (local $c i32) (local $v f64)
    (local.set $c (call $peek))
    (if (i32.eq (local.get $c) (i32.const 45))
      (then
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (call $nest (i32.const 1))
        (if (global.get $err) (then (return (f64.const 0))))
        (local.set $v (call $unary))
        (call $nest (i32.const -1))
        (return (f64.neg (local.get $v)))))
    (if (i32.eq (local.get $c) (i32.const 43))
      (then
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (call $nest (i32.const 1))
        (if (global.get $err) (then (return (f64.const 0))))
        (local.set $v (call $unary))
        (call $nest (i32.const -1))
        (return (local.get $v))))
    (call $power))

  (func $power (result f64)                 ;; ^ (right-associative)
    (local $b f64) (local $r f64)
    (local.set $b (call $primary))
    (if (global.get $err) (then (return (f64.const 0))))
    (if (i32.ne (call $peek) (i32.const 94)) (then (return (local.get $b))))
    (global.set $p (i32.add (global.get $p) (i32.const 1)))
    (call $nest (i32.const 1))
    (if (global.get $err) (then (return (f64.const 0))))
    (local.set $r (call $unary))
    (call $nest (i32.const -1))
    (local.set $r (call $pow (local.get $b) (local.get $r)))
    (if (i32.eqz (call $finite (local.get $r))) (then (call $set_err (i32.const 3))))
    (local.get $r))

  (func $primary (result f64)
    (local $c i32) (local $v f64)
    (local.set $c (call $peek))
    (if (i32.eq (local.get $c) (i32.const 40))
      (then
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (call $nest (i32.const 1))
        (if (global.get $err) (then (return (f64.const 0))))
        (local.set $v (call $expr))
        (call $nest (i32.const -1))
        (if (i32.eq (call $peek) (i32.const 41))
          (then (global.set $p (i32.add (global.get $p) (i32.const 1))))
          (else (call $set_err (i32.const 1))))
        (return (local.get $v))))
    (if (i32.or (call $is_digit (local.get $c))
                (i32.and (i32.eq (local.get $c) (i32.const 46))
                         (call $is_digit (i32.load8_u (i32.add (global.get $p) (i32.const 1))))))
      (then
        (local.set $v (call $parse_number))
        (if (i32.eqz (call $finite (local.get $v))) (then (call $set_err (i32.const 3))))   ;; too big for a double
        (return (local.get $v))))
    (call $set_err (i32.const 1))
    (f64.const 0))

  ;; digits [. digits]: up to 17 significant digits m and a power of ten p, value = m * 10^p.
  ;; With m < 2^53 and |p| <= 22 the result is correctly rounded (one exact mul/div).
  (func $parse_number (result f64)
    (local $m i64) (local $p10 i32) (local $c i32) (local $v f64)
    (block $int_done
      (loop $int
        (local.set $c (i32.load8_u (global.get $p)))
        (br_if $int_done (i32.eqz (call $is_digit (local.get $c))))
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (if (i64.lt_u (local.get $m) (i64.const 10000000000000000))
          (then (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 10))
                                        (i64.extend_i32_u (i32.sub (local.get $c) (i32.const 48))))))
          (else (local.set $p10 (i32.add (local.get $p10) (i32.const 1)))))
        (br $int)))
    (if (i32.eq (i32.load8_u (global.get $p)) (i32.const 46))
      (then
        (global.set $p (i32.add (global.get $p) (i32.const 1)))
        (block $frac_done
          (loop $frac
            (local.set $c (i32.load8_u (global.get $p)))
            (br_if $frac_done (i32.eqz (call $is_digit (local.get $c))))
            (global.set $p (i32.add (global.get $p) (i32.const 1)))
            (if (i64.lt_u (local.get $m) (i64.const 10000000000000000))
              (then
                (local.set $m (i64.add (i64.mul (local.get $m) (i64.const 10))
                                       (i64.extend_i32_u (i32.sub (local.get $c) (i32.const 48)))))
                (local.set $p10 (i32.sub (local.get $p10) (i32.const 1)))))
            (br $frac)))))
    (if (result f64) (i32.ge_s (local.get $p10) (i32.const 0))
      (then (f64.mul (f64.convert_i64_u (local.get $m)) (call $pow10 (local.get $p10))))
      (else
        ;; 10^n is infinite beyond n = 308, so divide in two steps for tiny numbers
        (local.set $v (f64.convert_i64_u (local.get $m)))
        (local.set $p10 (i32.sub (i32.const 0) (local.get $p10)))
        (if (i32.gt_s (local.get $p10) (i32.const 300))
          (then (local.set $v (f64.div (local.get $v) (call $pow10 (i32.const 300))))
                (local.set $p10 (i32.sub (local.get $p10) (i32.const 300)))))
        (f64.div (local.get $v) (call $pow10 (local.get $p10))))))

  (func $pow10 (param $n i32) (result f64)   ;; 10^n, exact up to 10^22
    (local $r f64)
    (local.set $r (f64.const 1))
    (block $done
      (loop $l
        (br_if $done (i32.le_s (local.get $n) (i32.const 0)))
        (local.set $r (f64.mul (local.get $r) (f64.const 10)))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br $l)))
    (local.get $r))

  ;; ---------- math ----------

  ;; exact remainder with the sign of the dividend, like C fmod: subtract |y|*2^k for k = n..0
  (func $fmod (param $x f64) (param $y f64) (result f64)
    (local $a f64) (local $t f64) (local $k i32)
    (local.set $a (f64.abs (local.get $x)))
    (local.set $t (f64.abs (local.get $y)))
    (if (i32.eqz (call $finite (local.get $a))) (then (return (f64.sub (local.get $a) (local.get $a)))))
    (if (f64.lt (local.get $a) (local.get $t)) (then (return (local.get $x))))
    (block $up_done
      (loop $up
        (br_if $up_done (f64.gt (f64.mul (local.get $t) (f64.const 2)) (local.get $a)))
        (local.set $t (f64.mul (local.get $t) (f64.const 2)))
        (local.set $k (i32.add (local.get $k) (i32.const 1)))
        (br $up)))
    (block $down_done
      (loop $down
        (br_if $down_done (i32.lt_s (local.get $k) (i32.const 0)))
        (if (f64.ge (local.get $a) (local.get $t)) (then (local.set $a (f64.sub (local.get $a) (local.get $t)))))
        (local.set $t (f64.mul (local.get $t) (f64.const 0.5)))
        (local.set $k (i32.sub (local.get $k) (i32.const 1)))
        (br $down)))
    (if (result f64) (f64.lt (local.get $x) (f64.const 0))
      (then (f64.neg (local.get $a))) (else (local.get $a))))

  ;; natural log of x > 0: x = m * 2^k with m in [0.7071, 1.4142), ln m = 2 atanh((m-1)/(m+1))
  (func $ln (param $x f64) (result f64)
    (local $bits i64) (local $k i32) (local $m f64) (local $z f64) (local $z2 f64)
    (local $term f64) (local $sum f64) (local $n f64)
    (local.set $bits (i64.reinterpret_f64 (local.get $x)))
    (local.set $k (i32.sub (i32.wrap_i64 (i64.shr_u (local.get $bits) (i64.const 52))) (i32.const 1023)))
    (local.set $m (f64.reinterpret_i64
      (i64.or (i64.and (local.get $bits) (i64.const 0x000FFFFFFFFFFFFF)) (i64.const 0x3FF0000000000000))))
    (if (f64.gt (local.get $m) (f64.const 1.4142135623730951))
      (then (local.set $m (f64.mul (local.get $m) (f64.const 0.5)))
            (local.set $k (i32.add (local.get $k) (i32.const 1)))))
    (local.set $z (f64.div (f64.sub (local.get $m) (f64.const 1)) (f64.add (local.get $m) (f64.const 1))))
    (local.set $z2 (f64.mul (local.get $z) (local.get $z)))
    (local.set $term (local.get $z))
    (local.set $sum (local.get $z))
    (local.set $n (f64.const 1))
    (block $done
      (loop $l
        (local.set $term (f64.mul (local.get $term) (local.get $z2)))
        (local.set $n (f64.add (local.get $n) (f64.const 2)))
        (br_if $done (f64.lt (f64.abs (local.get $term)) (f64.const 1e-20)))
        (local.set $sum (f64.add (local.get $sum) (f64.div (local.get $term) (local.get $n))))
        (br $l)))
    (f64.add (f64.mul (f64.convert_i32_s (local.get $k)) (global.get $LN2))
             (f64.mul (f64.const 2) (local.get $sum))))

  ;; e^y: y = k ln2 + r, e^r by Taylor, times 2^k
  (func $exp (param $y f64) (result f64)
    (local $k f64) (local $r f64) (local $term f64) (local $sum f64) (local $n f64) (local $ki i32)
    (if (f64.gt (local.get $y) (f64.const 710)) (then (return (f64.const inf))))
    (if (f64.lt (local.get $y) (f64.const -746)) (then (return (f64.const 0))))
    (local.set $k (f64.nearest (f64.div (local.get $y) (global.get $LN2))))
    ;; ln2 split into a high part with few bits and a low part, so k*ln2_hi is exact
    (local.set $r (f64.sub (f64.sub (local.get $y) (f64.mul (local.get $k) (f64.const 0.6931471803691238)))
                           (f64.mul (local.get $k) (f64.const 1.9082149292705877e-10))))
    (local.set $term (f64.const 1))
    (local.set $sum (f64.const 1))
    (local.set $n (f64.const 0))
    (block $done
      (loop $l
        (local.set $n (f64.add (local.get $n) (f64.const 1)))
        (local.set $term (f64.div (f64.mul (local.get $term) (local.get $r)) (local.get $n)))
        (br_if $done (f64.lt (f64.abs (local.get $term)) (f64.const 1e-20)))
        (local.set $sum (f64.add (local.get $sum) (local.get $term)))
        (br $l)))
    ;; multiply by 2^k in two steps so subnormal and large results come out right
    (local.set $ki (i32.trunc_f64_s (local.get $k)))
    (f64.mul (f64.mul (local.get $sum) (call $pow2 (i32.div_s (local.get $ki) (i32.const 2))))
             (call $pow2 (i32.sub (local.get $ki) (i32.div_s (local.get $ki) (i32.const 2))))))

  (func $pow2 (param $k i32) (result f64)   ;; 2^k for -1022 <= k <= 1023
    (f64.reinterpret_i64 (i64.shl (i64.extend_i32_s (i32.add (local.get $k) (i32.const 1023))) (i64.const 52))))

  (func $pow (param $b f64) (param $e f64) (result f64)
    (local $n i64) (local $r f64) (local $s f64) (local $neg i32)
    (if (f64.eq (local.get $e) (f64.const 0)) (then (return (f64.const 1))))
    (if (f64.eq (local.get $b) (f64.const 0))
      (then (if (f64.lt (local.get $e) (f64.const 0)) (then (return (f64.const inf))))
            (return (f64.const 0))))
    (if (f64.lt (local.get $b) (f64.const 0))
      (then
        (if (f64.ne (local.get $e) (f64.trunc (local.get $e))) (then (return (f64.const nan))))
        (local.set $neg (f64.ne (call $fmod (local.get $e) (f64.const 2)) (f64.const 0)))
        (local.set $b (f64.neg (local.get $b)))))
    ;; integer exponent below 2^31: square and multiply; otherwise exp(e * ln b)
    (if (i32.and (f64.eq (local.get $e) (f64.trunc (local.get $e)))
                 (f64.lt (f64.abs (local.get $e)) (f64.const 2147483648)))
      (then
        (local.set $n (i64.trunc_f64_s (f64.abs (local.get $e))))
        (local.set $r (f64.const 1))
        (local.set $s (local.get $b))
        (block $done
          (loop $l
            (if (i64.ne (i64.and (local.get $n) (i64.const 1)) (i64.const 0))
              (then (local.set $r (f64.mul (local.get $r) (local.get $s)))))
            (local.set $n (i64.shr_u (local.get $n) (i64.const 1)))
            (br_if $done (i64.eqz (local.get $n)))
            (local.set $s (f64.mul (local.get $s) (local.get $s)))
            (br $l)))
        (if (f64.lt (local.get $e) (f64.const 0)) (then (local.set $r (f64.div (f64.const 1) (local.get $r))))))
      (else (local.set $r (call $exp (f64.mul (local.get $e) (call $ln (local.get $b)))))))
    (if (result f64) (local.get $neg) (then (f64.neg (local.get $r))) (else (local.get $r))))

  ;; ---------- exact digits with a big number (limbs of 10^9 at address 2048) ----------

  (func $big_mul_small (param $f i64)
    (local $i i32) (local $t i64) (local $carry i64) (local $addr i32)
    (block $done
      (loop $l
        (br_if $done (i32.ge_u (local.get $i) (global.get $bn)))
        (local.set $addr (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3))))
        (local.set $t (i64.add (i64.mul (i64.load (local.get $addr)) (local.get $f)) (local.get $carry)))
        (i64.store (local.get $addr) (i64.rem_u (local.get $t) (i64.const 1000000000)))
        (local.set $carry (i64.div_u (local.get $t) (i64.const 1000000000)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (block $done2
      (loop $l2
        (br_if $done2 (i64.eqz (local.get $carry)))
        (i64.store (i32.add (i32.const 2048) (i32.shl (global.get $bn) (i32.const 3)))
                   (i64.rem_u (local.get $carry) (i64.const 1000000000)))
        (local.set $carry (i64.div_u (local.get $carry) (i64.const 1000000000)))
        (global.set $bn (i32.add (global.get $bn) (i32.const 1)))
        (br $l2))))

  ;; writes the decimal digits of the big number at 4096, returns their count
  (func $big_digits (result i32)
    (local $i i32) (local $pos i32) (local $limb i64) (local $j i32) (local $first i32)
    (local.set $pos (i32.const 4096))
    (local.set $i (i32.sub (global.get $bn) (i32.const 1)))
    (local.set $first (i32.const 1))
    (block $done
      (loop $l
        (br_if $done (i32.lt_s (local.get $i) (i32.const 0)))
        (local.set $limb (i64.load (i32.add (i32.const 2048) (i32.shl (local.get $i) (i32.const 3)))))
        ;; 9 digits per limb (fewer for the first one, without leading zeros)
        (local.set $j (i32.const 8))
        (block $dd
          (loop $digits
            (i32.store8 (i32.add (local.get $pos) (local.get $j))
                        (i32.add (i32.const 48) (i32.wrap_i64 (i64.rem_u (local.get $limb) (i64.const 10)))))
            (local.set $limb (i64.div_u (local.get $limb) (i64.const 10)))
            (br_if $dd (i32.eqz (local.get $j)))
            (local.set $j (i32.sub (local.get $j) (i32.const 1)))
            (br $digits)))
        (local.set $pos (i32.add (local.get $pos) (i32.const 9)))
        (local.set $i (i32.sub (local.get $i) (i32.const 1)))
        (br $l)))
    ;; drop leading zeros
    (local.set $j (i32.const 4096))
    (block $lz
      (loop $l3
        (br_if $lz (i32.ge_u (local.get $j) (i32.sub (local.get $pos) (i32.const 1))))
        (br_if $lz (i32.ne (i32.load8_u (local.get $j)) (i32.const 48)))
        (local.set $j (i32.add (local.get $j) (i32.const 1)))
        (br $l3)))
    (memory.copy (i32.const 4096) (local.get $j) (i32.sub (local.get $pos) (local.get $j)))
    (i32.sub (local.get $pos) (local.get $j)))

  (func $emit (param $c i32)
    (i32.store8 (global.get $out) (local.get $c))
    (global.set $out (i32.add (global.get $out) (i32.const 1))))

  (func $emit_digits (param $from i32) (param $to i32)   ;; digits [from, to) of the 12 at 4096
    (block $done
      (loop $l
        (br_if $done (i32.ge_s (local.get $from) (local.get $to)))
        (call $emit (i32.load8_u (i32.add (i32.const 4096) (local.get $from))))
        (local.set $from (i32.add (local.get $from) (i32.const 1)))
        (br $l))))

  ;; same output as C printf("%.12g"): exact digits, rounded to 12, ties to even
  (func $format12 (param $v f64)
    (local $bits i64) (local $m i64) (local $e2 i32) (local $n i32) (local $ex i32) (local $i i32)
    (local $up i32) (local $d i32) (local $c i32) (local $ae i32)
    (global.set $out (i32.const 1024))
    (if (f64.eq (local.get $v) (f64.const 0)) (then (call $emit (i32.const 48)) (return)))
    (if (f64.lt (local.get $v) (f64.const 0)) (then (call $emit (i32.const 45))))
    (local.set $bits (i64.reinterpret_f64 (f64.abs (local.get $v))))
    (local.set $m (i64.and (local.get $bits) (i64.const 0x000FFFFFFFFFFFFF)))
    (local.set $e2 (i32.wrap_i64 (i64.shr_u (local.get $bits) (i64.const 52))))
    (if (i32.eqz (local.get $e2))
      (then (local.set $e2 (i32.const -1074)))
      (else (local.set $m (i64.or (local.get $m) (i64.const 0x0010000000000000)))
            (local.set $e2 (i32.sub (local.get $e2) (i32.const 1075)))))
    ;; big number = m * 2^e2 (e2 >= 0) or m * 5^-e2 (e2 < 0)
    (i64.store (i32.const 2048) (i64.rem_u (local.get $m) (i64.const 1000000000)))
    (i64.store (i32.const 2056) (i64.div_u (local.get $m) (i64.const 1000000000)))
    (global.set $bn (if (result i32) (i64.eqz (i64.load (i32.const 2056))) (then (i32.const 1)) (else (i32.const 2))))
    (local.set $i (i32.const 0))
    (block $done
      (loop $l
        (br_if $done (i32.ge_s (local.get $i) (if (result i32) (i32.ge_s (local.get $e2) (i32.const 0))
                                                   (then (local.get $e2)) (else (i32.sub (i32.const 0) (local.get $e2))))))
        (call $big_mul_small (if (result i64) (i32.ge_s (local.get $e2) (i32.const 0)) (then (i64.const 2)) (else (i64.const 5))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (local.set $n (call $big_digits))
    (local.set $ex (i32.sub (local.get $n) (i32.const 1)))
    (if (i32.lt_s (local.get $e2) (i32.const 0)) (then (local.set $ex (i32.add (local.get $ex) (local.get $e2)))))
    ;; round to 12 digits: look at digit 13 and the rest
    (if (i32.gt_s (local.get $n) (i32.const 12))
      (then
        (local.set $c (i32.load8_u (i32.const 4108)))
        (if (i32.gt_u (local.get $c) (i32.const 53)) (then (local.set $up (i32.const 1))))
        (if (i32.eq (local.get $c) (i32.const 53))
          (then
            (local.set $up (i32.and (i32.load8_u (i32.const 4107)) (i32.const 1)))   ;; odd last digit
            (local.set $i (i32.const 13))
            (block $z
              (loop $l
                (br_if $z (i32.ge_s (local.get $i) (local.get $n)))
                (if (i32.ne (i32.load8_u (i32.add (i32.const 4096) (local.get $i))) (i32.const 48))
                  (then (local.set $up (i32.const 1))))
                (local.set $i (i32.add (local.get $i) (i32.const 1)))
                (br $l)))))
        (local.set $n (i32.const 12))
        (if (local.get $up)
          (then
            ;; add one to the 12-digit string
            (local.set $i (i32.const 11))
            (block $carry_done
              (loop $carry
                (local.set $c (i32.load8_u (i32.add (i32.const 4096) (local.get $i))))
                (if (i32.lt_u (local.get $c) (i32.const 57))
                  (then (i32.store8 (i32.add (i32.const 4096) (local.get $i)) (i32.add (local.get $c) (i32.const 1)))
                        (br $carry_done)))
                (i32.store8 (i32.add (i32.const 4096) (local.get $i)) (i32.const 48))
                (if (i32.eqz (local.get $i))
                  (then (i32.store8 (i32.const 4096) (i32.const 49))          ;; 999.. -> 100..
                        (local.set $ex (i32.add (local.get $ex) (i32.const 1)))
                        (br $carry_done)))
                (local.set $i (i32.sub (local.get $i) (i32.const 1)))
                (br $carry)))))))
    ;; drop trailing zeros
    (block $tz
      (loop $l
        (br_if $tz (i32.le_s (local.get $n) (i32.const 1)))
        (br_if $tz (i32.ne (i32.load8_u (i32.add (i32.const 4095) (local.get $n))) (i32.const 48)))
        (local.set $n (i32.sub (local.get $n) (i32.const 1)))
        (br $l)))
    (if (i32.or (i32.lt_s (local.get $ex) (i32.const -4)) (i32.ge_s (local.get $ex) (i32.const 12)))
      (then
        (call $emit_digits (i32.const 0) (i32.const 1))
        (if (i32.gt_s (local.get $n) (i32.const 1))
          (then (call $emit (i32.const 46)) (call $emit_digits (i32.const 1) (local.get $n))))
        (call $emit (i32.const 101))
        (call $emit (if (result i32) (i32.lt_s (local.get $ex) (i32.const 0)) (then (i32.const 45)) (else (i32.const 43))))
        (local.set $ae (if (result i32) (i32.lt_s (local.get $ex) (i32.const 0))
                         (then (i32.sub (i32.const 0) (local.get $ex))) (else (local.get $ex))))
        (if (i32.ge_s (local.get $ae) (i32.const 100))
          (then (call $emit (i32.add (i32.const 48) (i32.div_s (local.get $ae) (i32.const 100))))))
        (call $emit (i32.add (i32.const 48) (i32.rem_s (i32.div_s (local.get $ae) (i32.const 10)) (i32.const 10))))
        (call $emit (i32.add (i32.const 48) (i32.rem_s (local.get $ae) (i32.const 10))))
        (return)))
    (if (i32.lt_s (local.get $ex) (i32.const 0))
      (then
        (call $emit (i32.const 48)) (call $emit (i32.const 46))
        (local.set $i (i32.const -1))
        (block $z
          (loop $l
            (br_if $z (i32.le_s (local.get $i) (local.get $ex)))
            (call $emit (i32.const 48))
            (local.set $i (i32.sub (local.get $i) (i32.const 1)))
            (br $l)))
        (call $emit_digits (i32.const 0) (local.get $n))
        (return)))
    (if (i32.le_s (local.get $n) (i32.add (local.get $ex) (i32.const 1)))
      (then
        (call $emit_digits (i32.const 0) (local.get $n))
        (local.set $i (local.get $n))
        (block $z
          (loop $l
            (br_if $z (i32.gt_s (local.get $i) (local.get $ex)))
            (call $emit (i32.const 48))
            (local.set $i (i32.add (local.get $i) (i32.const 1)))
            (br $l)))
        (return)))
    (call $emit_digits (i32.const 0) (i32.add (local.get $ex) (i32.const 1)))
    (call $emit (i32.const 46))
    (call $emit_digits (i32.add (local.get $ex) (i32.const 1)) (local.get $n)))

  ;; ---------- evaluate one line ----------

  (func $evaluate (param $line i32)
    (local $v f64)
    (global.set $p (local.get $line))
    (global.set $err (i32.const 0))
    (global.set $depth (i32.const 0))
    (local.set $v (call $expr))
    (if (i32.and (i32.eqz (global.get $err)) (i32.ne (call $peek) (i32.const 0)))
      (then (call $set_err (i32.const 1))))
    (if (i32.and (i32.eqz (global.get $err)) (i32.eqz (call $finite (local.get $v))))
      (then (call $set_err (i32.const 3))))
    (if (i32.eq (global.get $err) (i32.const 1)) (then (call $write (i32.const 384) (i32.const 13))))
    (if (i32.eq (global.get $err) (i32.const 2)) (then (call $write (i32.const 400) (i32.const 23))))
    (if (i32.eq (global.get $err) (i32.const 3)) (then (call $write (i32.const 432) (i32.const 11))))
    (if (i32.eqz (global.get $err))
      (then
        (call $format12 (f64.add (local.get $v) (f64.const 0)))   ;; + 0 turns -0 into 0
        (call $write (i32.const 1024) (i32.sub (global.get $out) (i32.const 1024)))))
    (i32.store8 (i32.const 200) (i32.const 10))
    (call $write (i32.const 200) (i32.const 1)))

  ;; 0 = evaluate the line, 1 = blank (no output), 2 = syntax error (bad byte or too long);
  ;; a final CR is cut off here
  (func $classify (param $s i32) (result i32)
    (local $n i32) (local $i i32) (local $c i32) (local $blank i32)
    (local.set $n (global.get $line_len))
    (if (i32.ge_u (local.get $n) (i32.const 65536)) (then (return (i32.const 2))))
    (if (i32.and (i32.gt_u (local.get $n) (i32.const 0))
                 (i32.eq (i32.load8_u (i32.add (local.get $s) (i32.sub (local.get $n) (i32.const 1)))) (i32.const 13)))
      (then (local.set $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.set $blank (i32.const 1))
    (loop $l
      (if (i32.lt_u (local.get $i) (local.get $n))
        (then
          (local.set $c (i32.load8_u (i32.add (local.get $s) (local.get $i))))
          (local.set $i (i32.add (local.get $i) (i32.const 1)))
          (if (i32.and (i32.ne (local.get $c) (i32.const 32)) (i32.ne (local.get $c) (i32.const 9)))
            (then
              (local.set $blank (i32.const 0))
              ;; allowed: digits, ( ) * + - . / (not ,) % ^
              (if (i32.eqz (i32.or (i32.or (call $is_digit (local.get $c))
                                           (i32.and (i32.lt_u (i32.sub (local.get $c) (i32.const 40)) (i32.const 8))
                                                    (i32.ne (local.get $c) (i32.const 44))))
                                   (i32.or (i32.eq (local.get $c) (i32.const 37))
                                           (i32.eq (local.get $c) (i32.const 94)))))
                (then (return (i32.const 2))))))
          (br $l))))
    (if (local.get $blank) (then (return (i32.const 1))))
    (if (i32.gt_u (local.get $n) (i32.const 1000)) (then (return (i32.const 2))))
    (i32.store8 (i32.add (local.get $s) (local.get $n)) (i32.const 0))
    (i32.const 0))

  (func $is_blank (param $s i32) (result i32)
    (loop $l
      (if (call $is_space (i32.load8_u (local.get $s)))
        (then (local.set $s (i32.add (local.get $s) (i32.const 1))) (br $l))))
    (i32.eqz (i32.load8_u (local.get $s))))

  ;; true for "q", "quit" or "exit" with optional surrounding blanks
  (func $is_quit (param $s i32) (result i32)
    (local $start i32) (local $len i32)
    (loop $l1
      (if (call $is_space (i32.load8_u (local.get $s)))
        (then (local.set $s (i32.add (local.get $s) (i32.const 1))) (br $l1))))
    (local.set $start (local.get $s))
    (loop $l2
      (if (i32.lt_u (i32.sub (i32.load8_u (local.get $s)) (i32.const 97)) (i32.const 26))
        (then (local.set $s (i32.add (local.get $s) (i32.const 1))) (br $l2))))
    (local.set $len (i32.sub (local.get $s) (local.get $start)))
    (if (i32.eqz (call $is_blank (local.get $s))) (then (return (i32.const 0))))
    (if (i32.eq (local.get $len) (i32.const 1)) (then (return (i32.eq (i32.load8_u (local.get $start)) (i32.const 113)))))
    (if (i32.eq (local.get $len) (i32.const 4))
      (then (return (i32.or (i32.eq (i32.load (local.get $start)) (i32.const 0x74697571))     ;; "quit"
                            (i32.eq (i32.load (local.get $start)) (i32.const 0x74697865)))))) ;; "exit"
    (i32.const 0))

  (func $has_batch_flag (result i32)
    (local $argc i32) (local $i i32) (local $arg i32) (local $j i32) (local $ok i32)
    (drop (call $args_sizes_get (i32.const 16) (i32.const 20)))
    (local.set $argc (i32.load (i32.const 16)))
    (drop (call $args_get (i32.const 512) (i32.const 80000)))
    (local.set $i (i32.const 1))
    (block $done
      (loop $l
        (br_if $done (i32.ge_u (local.get $i) (local.get $argc)))
        (local.set $arg (i32.load (i32.add (i32.const 512) (i32.shl (local.get $i) (i32.const 2)))))
        (local.set $ok (i32.const 1))
        (local.set $j (i32.const 0))
        (block $cmp
          (loop $c
            (if (i32.ne (i32.load8_u (i32.add (local.get $arg) (local.get $j)))
                        (i32.load8_u (i32.add (i32.const 448) (local.get $j))))
              (then (local.set $ok (i32.const 0)) (br $cmp)))
            (br_if $cmp (i32.eqz (i32.load8_u (i32.add (i32.const 448) (local.get $j)))))
            (local.set $j (i32.add (local.get $j) (i32.const 1)))
            (br $c)))
        (if (local.get $ok) (then (return (i32.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
    (i32.const 0))

  (func (export "_start")
    (local $interactive i32) (local $line i32) (local $kind i32)
    ;; interactive when stdin is a character device (a terminal) and there is no --batch
    (drop (call $fd_fdstat_get (i32.const 0) (i32.const 24)))
    (local.set $interactive (i32.and (i32.eq (i32.load8_u (i32.const 24)) (i32.const 2))
                                     (i32.eqz (call $has_batch_flag))))
    (if (local.get $interactive)
      (then (call $write (i32.const 300) (i32.const 57)) (call $write (i32.const 380) (i32.const 2))))
    (block $end
      (loop $l
        (local.set $line (call $read_line))
        (br_if $end (i32.eq (local.get $line) (i32.const -1)))
        (if (local.get $interactive) (then (br_if $end (call $is_quit (local.get $line)))))
        (local.set $kind (call $classify (local.get $line)))
        (if (i32.eq (local.get $kind) (i32.const 2))
          (then (call $write (i32.const 384) (i32.const 13)) (call $write (i32.const 456) (i32.const 1))))
        (if (i32.eqz (local.get $kind)) (then (call $evaluate (local.get $line))))
        (if (local.get $interactive) (then (call $write (i32.const 380) (i32.const 2))))
        (br $l))))
)
