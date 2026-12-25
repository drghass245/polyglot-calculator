! Basic calculator: REPL, or batch mode with --batch / piped stdin.
module calc
  use, intrinsic :: ieee_arithmetic, only: ieee_is_finite, ieee_is_nan
  implicit none
  character(len=:), allocatable :: s   ! expression being parsed
  integer :: p                          ! current position in s
  character(len=32) :: err              ! first error, or empty
  integer :: depth                      ! open ( + unary signs + pending ^
  integer, parameter :: max_len = 1000  ! longer lines are a syntax error
  integer, parameter :: max_depth = 100 ! deeper nesting is a syntax error
contains

  subroutine nest(step)
    integer, intent(in) :: step
    depth = depth + step
    if (depth > max_depth) call fail('syntax')
  end subroutine

  subroutine fail(msg)
    character(len=*), intent(in) :: msg
    if (err == '') err = msg
  end subroutine

  character function peek()
    do while (p <= len(s))
      if (s(p:p) /= ' ' .and. s(p:p) /= char(9) .and. s(p:p) /= char(13)) exit
      p = p + 1
    end do
    peek = char(0)
    if (p <= len(s)) peek = s(p:p)
  end function

  logical function is_digit(i)
    integer, intent(in) :: i
    is_digit = .false.
    if (i <= len(s)) is_digit = s(i:i) >= '0' .and. s(i:i) <= '9'
  end function

  recursive function expr() result(v)   ! + -
    real(8) :: v
    character :: c
    v = term()
    do
      c = peek()
      if (c /= '+' .and. c /= '-') exit
      p = p + 1
      if (c == '+') then
        v = v + term()
      else
        v = v - term()
      end if
    end do
  end function

  recursive function term() result(v)   ! * / %
    real(8) :: v, r
    character :: c
    v = unary()
    do
      c = peek()
      if (c /= '*' .and. c /= '/' .and. c /= '%') exit
      p = p + 1
      r = unary()
      if (c == '*') then
        v = v * r
      else if (r == 0) then
        call fail('division by zero')
      else if (c == '/') then
        v = v / r
      else
        v = mod(v, r)   ! sign of the dividend, like C fmod
      end if
    end do
  end function

  recursive function unary() result(v)  ! - +
    real(8) :: v
    if (peek() == '-') then
      p = p + 1
      call nest(1)
      v = -unary()
      call nest(-1)
    else if (peek() == '+') then
      p = p + 1
      call nest(1)
      v = unary()
      call nest(-1)
    else
      v = power()
    end if
  end function

  recursive function power() result(v)  ! ^ (right-associative)
    real(8) :: v, e
    v = primary()
    if (peek() /= '^') return
    p = p + 1
    call nest(1)
    e = unary()
    call nest(-1)
    if (v < 0 .and. e /= aint(e)) then
      call fail('math')                 ! negative base needs an integer exponent
      return
    end if
    if (v == 0 .and. e < 0) then
      call fail('math')
      return
    end if
    if (v < 0) then
      v = (-v) ** e                     ! integer exponent here; sign from parity
      if (mod(e, 2d0) /= 0) v = -v
    else
      v = v ** e
    end if
    if (.not. ieee_is_finite(v)) call fail('math')
  end function

  recursive function primary() result(v)
    real(8) :: v
    integer :: start, ios
    v = 0
    if (peek() == '(') then
      p = p + 1
      call nest(1)
      v = expr()
      if (peek() == ')') then
        p = p + 1
      else
        call fail('syntax')
      end if
      call nest(-1)
    else if (is_digit(p) .or. (peek() == '.' .and. is_digit(p + 1))) then
      start = p
      do while (is_digit(p))
        p = p + 1
      end do
      if (p <= len(s)) then
        if (s(p:p) == '.') p = p + 1
      end if
      do while (is_digit(p))
        p = p + 1
      end do
      read (s(start:p - 1), *, iostat=ios) v
      if (ios /= 0 .or. .not. ieee_is_finite(v)) then
        v = 0
        call fail('math')                 ! too big for a double
      end if
    else
      call fail('syntax')
    end if
  end function

  ! Same output as C printf("%.12g").
  function format(v) result(out)
    real(8), intent(in) :: v
    character(len=:), allocatable :: out
    character(len=64) :: buf
    character(len=16) :: fmt
    integer :: e, k
    if (v == 0) then
      out = '0'
      return
    end if
    write (buf, '(ES20.11E3)') v             ! d.dddddddddddE+XXX
    k = index(buf, 'E')
    read (buf(k + 1:), *) e
    if (e < -4 .or. e >= 12) then
      out = trim_zeros(adjustl(buf(1:k - 1)))
      write (buf, '(I0.2)') abs(e)
      out = out // 'e' // merge('-', '+', e < 0) // trim(adjustl(buf))
      return
    end if
    write (fmt, '(A,I0,A)') '(F40.', 11 - e, ')'
    write (buf, fmt) v
    out = trim_zeros(adjustl(buf))
    if (out(1:1) == '.') out = '0' // out           ! some compilers omit the leading zero
    if (out(1:2) == '-.') out = '-0' // out(2:)
  end function

  function trim_zeros(t) result(out)
    character(len=*), intent(in) :: t
    character(len=:), allocatable :: out
    integer :: n
    out = trim(t)
    if (index(out, '.') == 0) return
    n = len(out)
    do while (out(n:n) == '0')
      n = n - 1
    end do
    if (out(n:n) == '.') n = n - 1
    out = out(1:n)
  end function

  function evaluate(text) result(out)
    character(len=*), intent(in) :: text
    character(len=:), allocatable :: out
    real(8) :: v
    s = text
    p = 1
    err = ''
    depth = 0
    v = expr()
    if (peek() /= char(0)) call fail('syntax')
    if (err == '' .and. .not. ieee_is_finite(v)) call fail('math')
    if (err /= '') then
      out = 'Error: ' // trim(err)
    else
      out = format(v)
    end if
  end function
end module

program main
  use calc
  use, intrinsic :: iso_fortran_env, only: iostat_eor
  implicit none
  character(len=max_len) :: line
  character(len=256) :: chunk, arg
  integer :: ios, i, n
  logical :: interactive, blank, bad, eof
  interactive = isatty(5)                      ! stdin is a terminal (GNU Fortran)
  do i = 1, command_argument_count()
    call get_command_argument(i, arg)
    if (arg == '--batch') interactive = .false.
  end do
  if (interactive) then
    write (*, '(A)') 'Calculator (Fortran). Type an expression, q to quit.'
    write (*, '(A)', advance='no') '> '
    flush (6)
  end if
  do
    call read_line()
    if (eof) exit
    if (interactive .and. n <= max_len) then
      if (adjustl(line(1:n)) == 'q' .or. adjustl(line(1:n)) == 'quit' &
          .or. adjustl(line(1:n)) == 'exit') exit
    end if
    if (.not. blank) then
      if (bad .or. n > max_len) then
        write (*, '(A)') 'Error: syntax'
      else
        write (*, '(A)') evaluate(line(1:n))
      end if
    end if
    if (interactive) then
      write (*, '(A)', advance='no') '> '
      flush (6)
    end if
  end do

contains

  subroutine add_byte(c)
    character, intent(in) :: c
    n = n + 1
    if (n <= max_len) line(n:n) = c
    if (c /= ' ' .and. c /= char(9)) blank = .false.
    if (c == char(0) .or. index('0123456789+-*/%^(). ' // char(9), c) == 0) bad = .true.
  end subroutine

  ! Reads one line as bytes in chunks, so a long line is consumed whole.
  ! A trailing CR is dropped. n counts all bytes (only max_len are kept).
  subroutine read_line()
    integer :: got, k
    character :: prev
    logical :: have_prev
    n = 0
    blank = .true.
    bad = .false.
    eof = .false.
    have_prev = .false.   ! prev: last byte, held back so that a trailing CR can be dropped
    do
      got = 0
      read (*, '(A)', advance='no', size=got, iostat=ios) chunk
      do k = 1, got
        if (have_prev) call add_byte(prev)
        prev = chunk(k:k)
        have_prev = .true.
      end do
      if (ios /= 0) exit
    end do
    if (ios /= iostat_eor .and. .not. have_prev) then
      eof = .true.
      return
    end if
    if (have_prev .and. prev /= char(13)) call add_byte(prev)
  end subroutine
end program
