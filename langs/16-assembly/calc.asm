; Basic calculator in x86-64 assembly (NASM): REPL, or batch mode with --batch / piped stdin.
; No C library: Linux system calls directly, or kernel32 on Windows (build with -DWINDOWS).
;
; Registers: r12 = current position in the expression while parsing.
; Doubles are passed and returned in xmm0 (second argument in xmm1).
; pow and fmod use the x87 FPU (80-bit) for accuracy.

default rel

%ifdef WINDOWS
extern GetStdHandle, ReadFile, WriteFile, ExitProcess, GetConsoleMode, GetCommandLineA
%endif

BUFSIZE equ 65536
MAXLEN  equ 1000                ; longer lines are a syntax error
MAXDEPTH equ 100                ; deeper nesting of ( unary-signs ^ is a syntax error

section .data
banner      db "Calculator (Assembly). Type an expression, q to quit.", 10
banner_len  equ $ - banner
prompt      db "> "
newline     db 10
msg_syntax  db "Error: syntax", 0
msg_divzero db "Error: division by zero", 0
msg_math    db "Error: math", 0
batch_flag  db "--batch", 0
align 16                        ; andpd/xorpd memory operands must be 16-byte aligned
abs_mask    dq 0x7FFFFFFFFFFFFFFF, 0
sign_mask   dq 0x8000000000000000, 0
ten         dq 10.0
half        dq 0.5
one         dq 1.0
zero        dq 0.0
plus_inf    dq 0x7FF0000000000000
a_nan       dq 0x7FF8000000000000

section .bss
inbuf       resb BUFSIZE
outbuf      resb 128
digits      resb 16
in_start    resq 1          ; first unread byte in inbuf
in_end      resq 1          ; end of data in inbuf
line_len    resq 1          ; length of the line returned by read_line (BUFSIZE = too long)
toolong     resb 1          ; 0 = normal; else skipping a line that does not fit in inbuf
                                ; (1 = only spaces/tabs so far, 2 = something else seen)
depth       resq 1          ; current nesting depth while parsing
saved_rsp   resq 1          ; stack pointer to restore on a calculation error
init_rsp    resq 1          ; Linux: stack at entry (argc, argv)
tmp_q       resq 1
tmp_d       resq 1
tmp_e       resq 1
interactive resq 1
%ifdef WINDOWS
h_in        resq 1
h_out       resq 1
io_count    resd 2
%endif

section .text
global start
global _start

; ======================================================================
; OS layer. Every routine may clobber rax, rcx, rdx, rsi, rdi, r8-r11.
; ======================================================================

%ifdef WINDOWS

%macro WINCALL 1            ; call a kernel32 function with an aligned stack and shadow space
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 48
    call %1
    mov rsp, rbp
    pop rbp
%endmacro

os_init:
    mov ecx, -10                ; STD_INPUT_HANDLE
    WINCALL GetStdHandle
    mov [h_in], rax
    mov ecx, -11                ; STD_OUTPUT_HANDLE
    WINCALL GetStdHandle
    mov [h_out], rax
    ret

os_read:                        ; rdi = buffer, rsi = size -> rax = bytes read (0 = end of input)
    mov rcx, [h_in]
    mov rdx, rdi
    mov r8, rsi
    lea r9, [io_count]
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 48
    mov qword [rsp + 32], 0     ; lpOverlapped = NULL
    call ReadFile
    mov rsp, rbp
    pop rbp
    test eax, eax
    jz .eof
    mov eax, [io_count]
    ret
.eof:
    xor eax, eax
    ret

os_write:                       ; rdi = buffer, rsi = length
    mov rcx, [h_out]
    mov rdx, rdi
    mov r8, rsi
    lea r9, [io_count]
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 48
    mov qword [rsp + 32], 0
    call WriteFile
    mov rsp, rbp
    pop rbp
    ret

os_exit:
    xor ecx, ecx
    WINCALL ExitProcess

os_isatty:                      ; -> rax = 1 if stdin is a console
    mov rcx, [h_in]
    lea rdx, [io_count]
    WINCALL GetConsoleMode
    test eax, eax
    setnz al
    movzx eax, al
    ret

os_batch_flag:                  ; -> rax = 1 if "--batch" is on the command line
    WINCALL GetCommandLineA
    mov rsi, rax
.next:
    cmp byte [rsi], 0
    je .no
    lea rdi, [batch_flag]
    mov rcx, rsi
.cmp:
    mov al, [rdi]
    test al, al
    jz .yes
    cmp al, [rcx]
    jne .advance
    inc rdi
    inc rcx
    jmp .cmp
.advance:
    inc rsi
    jmp .next
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

%else ; Linux

os_init:
    ret

os_read:                        ; rdi = buffer, rsi = size -> rax = bytes read (0 = end of input)
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi                ; fd 0
    xor eax, eax                ; sys_read
    syscall
    test rax, rax
    jns .ok
    xor eax, eax
.ok:
    ret

os_write:                       ; rdi = buffer, rsi = length
    mov rdx, rsi
    mov rsi, rdi
    mov edi, 1                  ; fd 1
    mov eax, 1                  ; sys_write
    syscall
    ret

os_exit:
    xor edi, edi
    mov eax, 60                 ; sys_exit
    syscall

os_isatty:                      ; -> rax = 1 if stdin is a terminal (ioctl TCGETS succeeds)
    sub rsp, 64
    xor edi, edi
    mov esi, 0x5401             ; TCGETS
    mov rdx, rsp
    mov eax, 16                 ; sys_ioctl
    syscall
    add rsp, 64
    test rax, rax
    sete al
    movzx eax, al
    ret

os_batch_flag:                  ; -> rax = 1 if an argument equals "--batch"
    mov rbx, [init_rsp]
    mov rcx, [rbx]              ; argc
    lea rbx, [rbx + 16]         ; argv[1]
.arg:
    dec rcx
    jle .no
    mov rsi, [rbx]
    lea rdi, [batch_flag]
.cmp:
    mov al, [rdi]
    cmp al, [rsi]
    jne .next
    test al, al
    jz .yes
    inc rdi
    inc rsi
    jmp .cmp
.next:
    add rbx, 8
    jmp .arg
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

%endif

; ======================================================================
; Main loop
; ======================================================================

start:
_start:
    mov [init_rsp], rsp
    and rsp, -16
    fninit                      ; x87: 64-bit precision, round to nearest
    call os_init
    call os_isatty
    mov [interactive], rax
    call os_batch_flag
    test rax, rax
    jz .flags_done
    mov qword [interactive], 0
.flags_done:
    cmp qword [interactive], 0
    je .loop
    lea rdi, [banner]
    mov esi, banner_len
    call os_write
    call write_prompt
.loop:
    call read_line              ; rax = line (0-terminated) or 0 at end of input
    test rax, rax
    jz .quit
    mov rbx, rax
    cmp qword [interactive], 0
    je .eval
    mov rsi, rbx
    call is_quit_command
    test eax, eax
    jnz .quit
.eval:
    mov rsi, rbx
    call classify
    cmp eax, 1
    je .next                    ; blank line: no output
    cmp eax, 2
    je .bad_line
    mov rsi, rbx
    call evaluate               ; result text in outbuf, rax = length
    jmp .print
.bad_line:
    lea rsi, [msg_syntax]
    call copy_msg
.print:
    lea rdi, [outbuf]
    mov byte [rdi + rax], 10
    lea rsi, [rax + 1]
    call os_write
.next:
    cmp qword [interactive], 0
    je .loop
    call write_prompt
    jmp .loop
.quit:
    call os_exit

write_prompt:
    lea rdi, [prompt]
    mov esi, 2
    jmp os_write

; read_line -> rax = pointer to the next line (newline replaced by 0), or 0 at end of input
; [line_len] = its length. A line that does not fit in inbuf is skipped to its end and comes
; back as an empty line (only spaces/tabs) or with line_len = BUFSIZE (anything else).
read_line:
    push rbx
.search:
    mov rbx, [in_start]
    mov rcx, rbx
.scan:
    cmp rcx, [in_end]
    jae .need_more
    lea rdx, [inbuf]
    cmp byte [rdx + rcx], 10
    je .found
    inc rcx
    jmp .scan
.found:
    lea rdx, [inbuf]
    mov byte [rdx + rcx], 0
    mov rax, rcx
    sub rax, rbx
    mov [line_len], rax
    inc rcx
    mov [in_start], rcx
    lea rax, [rdx + rbx]
    cmp byte [toolong], 0
    jne .long_end
    pop rbx
    ret
.long_end:                      ; last piece of a long line: rbx..rcx-1 is the newline
    dec rcx
    call mark_end
    jmp .finish_long
.need_more:
    cmp byte [toolong], 0
    jne .discard
    test rbx, rbx               ; move the unfinished line to the start of the buffer
    jz .read
    lea rsi, [inbuf]
    add rsi, rbx
    lea rdi, [inbuf]
    mov rcx, [in_end]
    sub rcx, rbx
    rep movsb
    sub [in_end], rbx
    mov qword [in_start], 0
.read:
    mov rax, [in_end]
    cmp rax, BUFSIZE - 1
    jae .overflow               ; buffer full and still no newline
    lea rdi, [inbuf]
    add rdi, rax
    mov rsi, BUFSIZE - 1
    sub rsi, rax
    call os_read
    test rax, rax
    jz .flush
    add [in_end], rax
    jmp .search
.overflow:
    mov byte [toolong], 1
.discard:                       ; drop the buffered part of a long line
    mov rbx, [in_start]
    mov rcx, [in_end]
    call mark_nonblank
    mov qword [in_start], 0
    mov qword [in_end], 0
    jmp .read
.flush:                         ; end of input: return the last unterminated line, if any
    mov rcx, [in_end]
    cmp byte [toolong], 0
    jne .flush_long
    cmp rcx, [in_start]
    je .eof
    lea rdx, [inbuf]
    mov byte [rdx + rcx], 0
    mov rax, rcx
    sub rax, [in_start]
    mov [line_len], rax
    mov rax, [in_start]
    mov [in_start], rcx
    add rax, rdx
    pop rbx
    ret
.flush_long:
    mov rbx, [in_start]
    call mark_end
.finish_long:
    mov qword [line_len], 0     ; only spaces/tabs: a blank line
    cmp byte [toolong], 1
    je .long_done
    mov qword [line_len], BUFSIZE
.long_done:
    mov byte [toolong], 0
    lea rax, [inbuf]
    mov byte [rax], 0
    pop rbx
    ret
.eof:
    xor eax, eax
    pop rbx
    ret

; mark_end: like mark_nonblank for rbx..rcx, but a final CR is ignored
mark_end:
    cmp rcx, rbx
    jbe mark_nonblank
    lea rdx, [inbuf]
    cmp byte [rdx + rcx - 1], 13
    jne mark_nonblank
    dec rcx
; mark_nonblank: toolong = 2 if inbuf[rbx..rcx-1] has a byte other than space/tab
mark_nonblank:
    lea rdx, [inbuf]
.next:
    cmp rbx, rcx
    jae .done
    mov al, [rdx + rbx]
    inc rbx
    cmp al, ' '
    je .next
    cmp al, 9
    je .next
    mov byte [toolong], 2
.done:
    ret

; classify: rsi = line, [line_len] = its length (a final CR is cut off here)
; -> eax = 0 evaluate it, 1 blank (no output), 2 syntax error (bad byte or too long)
classify:
    mov rcx, [line_len]
    cmp rcx, BUFSIZE
    jae .bad
    test rcx, rcx
    jz .check
    cmp byte [rsi + rcx - 1], 13
    jne .check
    dec rcx
    mov byte [rsi + rcx], 0
.check:
    xor r8d, r8d                ; 1 once a byte other than space/tab is seen
    xor edx, edx
.byte:
    cmp rdx, rcx
    jae .end
    movzx eax, byte [rsi + rdx]
    inc rdx
    cmp al, ' '
    je .byte
    cmp al, 9
    je .byte
    mov r8d, 1
    cmp al, '0'
    jb .low
    cmp al, '9'
    jbe .byte
    cmp al, '^'
    je .byte
    jmp .bad
.low:                           ; allowed: % ( ) * + - . /  (not , and not & ')
    cmp al, '%'
    je .byte
    cmp al, '('
    jb .bad
    cmp al, ','
    je .bad
    jmp .byte
.end:
    test r8d, r8d
    jz .blank
    cmp rcx, MAXLEN
    ja .bad
    xor eax, eax
    ret
.blank:
    mov eax, 1
    ret
.bad:
    mov eax, 2
    ret

; is_quit_command: rsi = line -> eax = 1 for "q", "quit" or "exit" (surrounding spaces allowed)
is_quit_command:
    call skip_ws_rsi
    mov rdi, rsi                ; word start
.word:
    mov al, [rsi]
    cmp al, 'a'
    jb .word_end
    cmp al, 'z'
    ja .word_end
    inc rsi
    jmp .word
.word_end:
    mov rcx, rsi
    sub rcx, rdi                ; word length
    call skip_ws_rsi
    cmp byte [rsi], 0
    jne .no
    cmp rcx, 1
    jne .four
    cmp byte [rdi], 'q'
    je .yes
    jmp .no
.four:
    cmp rcx, 4
    jne .no
    cmp dword [rdi], 'quit'
    je .yes
    cmp dword [rdi], 'exit'
    je .yes
.no:
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

skip_ws_rsi:
    mov al, [rsi]
    cmp al, ' '
    je .s
    cmp al, 9
    je .s
    cmp al, 13
    je .s
    ret
.s:
    inc rsi
    jmp skip_ws_rsi

; ======================================================================
; Parser (recursive descent). Errors jump to err_* which restore saved_rsp.
; ======================================================================

; evaluate: rsi = expression -> text in outbuf, rax = length
evaluate:
    mov r12, rsi
    mov qword [depth], 0
    mov [saved_rsp], rsp
    call expr
    call peek
    test al, al
    jnz err_syntax
    call check_finite
    jmp format

err_syntax:
    lea rsi, [msg_syntax]
    jmp error_out
err_divzero:
    lea rsi, [msg_divzero]
    jmp error_out
err_math:
    lea rsi, [msg_math]
error_out:                      ; unwind to evaluate's frame and return the message
    mov rsp, [saved_rsp]
copy_msg:                       ; rsi = message -> outbuf, rax = length
    lea rdi, [outbuf]
    xor eax, eax
.copy:
    mov cl, [rsi + rax]
    test cl, cl
    jz .done
    mov [rdi + rax], cl
    inc rax
    jmp .copy
.done:
    ret

check_finite:                   ; math error if xmm0 is inf or nan
    movq rax, xmm0
    shr rax, 52
    and eax, 0x7FF
    cmp eax, 0x7FF
    je err_math
    ret

peek:                           ; skip whitespace -> al = current character
    mov al, [r12]
    cmp al, ' '
    je .s
    cmp al, 9
    je .s
    cmp al, 13
    je .s
    ret
.s:
    inc r12
    jmp peek

expr:                           ; + -
    call term
.loop:
    call peek
    cmp al, '+'
    je .op
    cmp al, '-'
    je .op
    ret
.op:
    inc r12
    sub rsp, 16
    movsd [rsp], xmm0
    mov [rsp + 8], al
    call term
    movapd xmm1, xmm0
    movsd xmm0, [rsp]
    mov al, [rsp + 8]
    add rsp, 16
    cmp al, '+'
    jne .sub
    addsd xmm0, xmm1
    jmp .loop
.sub:
    subsd xmm0, xmm1
    jmp .loop

term:                           ; * / %
    call unary
.loop:
    call peek
    cmp al, '*'
    je .op
    cmp al, '/'
    je .op
    cmp al, '%'
    je .op
    ret
.op:
    inc r12
    sub rsp, 16
    movsd [rsp], xmm0
    mov [rsp + 8], al
    call unary
    movapd xmm1, xmm0
    movsd xmm0, [rsp]
    mov al, [rsp + 8]
    add rsp, 16
    cmp al, '*'
    jne .div_or_mod
    mulsd xmm0, xmm1
    jmp .loop
.div_or_mod:
    ucomisd xmm1, [zero]
    jp .nonzero                 ; nan is not zero
    je err_divzero
.nonzero:
    cmp al, '/'
    jne .mod
    divsd xmm0, xmm1
    jmp .loop
.mod:
    call fmod
    jmp .loop

unary:                          ; - +
    call peek
    cmp al, '-'
    je .neg
    cmp al, '+'
    je .plus
    jmp power
.neg:
    inc r12
    call nest
    call unary
    dec qword [depth]
    xorpd xmm0, [sign_mask]
    ret
.plus:
    inc r12
    call nest
    call unary
    dec qword [depth]
    ret

nest:                           ; one level deeper; too deep is a syntax error
    inc qword [depth]
    cmp qword [depth], MAXDEPTH
    ja err_syntax
    ret

power:                          ; ^ (right-associative)
    call primary
    call peek
    cmp al, '^'
    je .op
    ret
.op:
    inc r12
    sub rsp, 16
    movsd [rsp], xmm0
    call nest
    call unary
    dec qword [depth]
    movapd xmm1, xmm0
    movsd xmm0, [rsp]
    add rsp, 16
    call pow
    jmp check_finite

primary:
    call peek
    cmp al, '('
    je .paren
    cmp al, '.'
    je .dot
    sub al, '0'
    cmp al, 9
    jbe parse_number
    jmp err_syntax
.dot:
    mov al, [r12 + 1]
    sub al, '0'
    cmp al, 9
    jbe parse_number
    jmp err_syntax
.paren:
    inc r12
    call nest
    call expr
    call peek
    cmp al, ')'
    jne err_syntax
    inc r12
    dec qword [depth]
    ret

; parse_number: digits [. digits] at r12 -> xmm0
; Keeps up to 17 significant digits as an integer m and a power of ten p: value = m * 10^p.
parse_number:
    xor eax, eax                ; m
    xor r8d, r8d                ; p
    mov r9, 10000000000000000   ; 1e16: room to append one more digit
.int:
    movzx ecx, byte [r12]
    sub ecx, '0'
    cmp ecx, 9
    ja .int_done
    inc r12
    cmp rax, r9
    jae .int_drop
    imul rax, rax, 10
    add rax, rcx
    jmp .int
.int_drop:
    inc r8                      ; digit does not fit: scale instead
    jmp .int
.int_done:
    cmp byte [r12], '.'
    jne .build
    inc r12
.frac:
    movzx ecx, byte [r12]
    sub ecx, '0'
    cmp ecx, 9
    ja .build
    inc r12
    cmp rax, r9
    jae .frac                   ; extra fractional digits are ignored
    imul rax, rax, 10
    add rax, rcx
    dec r8
    jmp .frac
.build:
    mov [tmp_q], rax
    mov rax, r8
    call scale_by_pow10         ; st0 = m * 10^p
    fstp qword [tmp_d]
    movsd xmm0, [tmp_d]
    jmp check_finite            ; a literal too big for a double is a math error

; scale_by_pow10: tmp_q = integer m, rax = p -> st0 = m * 10^p (x87)
scale_by_pow10:
    push rax
    test rax, rax
    jns .pos
    neg rax
.pos:
    call pow10_x87              ; st0 = 10^|p|
    fild qword [tmp_q]          ; st0 = m, st1 = 10^|p|
    pop rax
    test rax, rax
    js .div
    fmulp st1, st0
    ret
.div:
    fdivrp st1, st0             ; m / 10^|p|
    ret

; pow10_x87: rax = n >= 0 -> st0 = 10^n (exact up to 10^27)
pow10_x87:
    fld1
    mov rcx, rax
.loop:
    test rcx, rcx
    jz .done
    fmul qword [ten]
    dec rcx
    jmp .loop
.done:
    ret

; fmod: xmm0 % xmm1 -> xmm0 (sign of the dividend, like C fmod)
fmod:
    movsd [tmp_d], xmm1
    fld qword [tmp_d]
    movsd [tmp_d], xmm0
    fld qword [tmp_d]           ; st0 = x, st1 = y
.again:
    fprem
    fnstsw ax
    test ah, 4                  ; C2 set: reduction incomplete
    jnz .again
    fstp qword [tmp_d]
    fstp st0
    movsd xmm0, [tmp_d]
    ret

; pow: xmm0 ^ xmm1 -> xmm0 (inf or nan when undefined; the caller turns that into a math error)
pow:
    ucomisd xmm1, [zero]
    jp .exp_nonzero
    jne .exp_nonzero
    movsd xmm0, [one]           ; x^0 = 1
    ret
.exp_nonzero:
    xor r8d, r8d                ; 1 = negate the result
    ucomisd xmm0, [zero]
    jp .general
    jne .base_nonzero
    ucomisd xmm1, [zero]        ; 0^e
    ja .zero_result
    movsd xmm0, [plus_inf]
    ret
.zero_result:
    xorpd xmm0, xmm0
    ret
.base_nonzero:
    ja .general                 ; positive base
    movsd [tmp_e], xmm1         ; negative base: exponent must be an integer
    fld qword [tmp_e]
    fld st0
    frndint
    fcomip st0, st1
    fstp st0
    jne .nan
    fld qword [tmp_e]           ; odd exponent -> negative result
    fmul qword [half]
    fld st0
    frndint
    fcomip st0, st1
    fstp st0
    je .even
    mov r8d, 1
.even:
    andpd xmm0, [abs_mask]
.general:                       ; |x|^e = 2^(e * log2 |x|)
    movsd [tmp_e], xmm1
    movsd [tmp_d], xmm0
    fld qword [tmp_e]
    fld qword [tmp_d]
    fyl2x                       ; st0 = y = e * log2(x)
    fld st0
    frndint                     ; st0 = n, st1 = y
    fsub st1, st0               ; st1 = f = y - n
    fxch st1
    f2xm1                       ; st0 = 2^f - 1
    fadd qword [one]
    fscale                      ; st0 = 2^f * 2^n
    fstp st1
    fstp qword [tmp_d]
    movsd xmm0, [tmp_d]
    test r8d, r8d
    jz .done
    xorpd xmm0, [sign_mask]
.done:
    ret
.nan:
    movsd xmm0, [a_nan]
    ret

; ======================================================================
; format: finite xmm0 -> outbuf like C printf("%.12g"), rax = length
; ======================================================================
format:
    lea rdi, [outbuf]
    ucomisd xmm0, [zero]
    jne .nonzero
    mov byte [rdi], '0'         ; also turns -0 into 0
    mov eax, 1
    ret
.nonzero:
    movmskpd eax, xmm0
    test eax, 1
    jz .positive
    mov byte [rdi], '-'
    inc rdi
    andpd xmm0, [abs_mask]
.positive:
    movsd [tmp_d], xmm0
    fldlg2                      ; k = round(log10(a)): first guess of the decimal exponent
    fld qword [tmp_d]
    fyl2x
    fistp qword [tmp_e]
    mov rbx, [tmp_e]
.scale:                         ; n = round(a * 10^(11 - k)) must have exactly 12 digits
    mov rax, 11
    sub rax, rbx
    push rax
    test rax, rax
    jns .p
    neg rax
.p:
    call pow10_x87
    fld qword [tmp_d]
    pop rax
    test rax, rax
    js .divide
    fmulp st1, st0
    jmp .rounded
.divide:
    fdivrp st1, st0
.rounded:
    frndint
    fistp qword [tmp_q]
    mov rax, [tmp_q]
    mov rcx, 1000000000000
    cmp rax, rcx
    jb .not_too_big
    inc rbx
    jmp .scale
.not_too_big:
    mov rcx, 100000000000
    cmp rax, rcx
    jae .to_digits
    dec rbx
    jmp .scale
.to_digits:                     ; 12 digits of n into digits[0..11]
    mov ecx, 11
    mov r8, 10
.digit:
    xor edx, edx
    div r8
    add dl, '0'
    lea rsi, [digits]
    mov [rsi + rcx], dl
    dec ecx
    jns .digit
    lea rsi, [digits]
    mov r9, 11                  ; r9 = index of the last nonzero digit
.trim:
    cmp byte [rsi + r9], '0'
    jne .trimmed
    dec r9
    jmp .trim
.trimmed:
    cmp rbx, -4
    jl .scientific
    cmp rbx, 12
    jge .scientific
    test rbx, rbx
    js .small
    xor ecx, ecx                ; fixed, k >= 0: digits[0..k] [. digits[k+1..last]]
.int_part:
    mov al, [rsi + rcx]
    stosb
    inc rcx
    cmp rcx, rbx
    jle .int_part
    cmp r9, rbx
    jle .finish
    mov al, '.'
    stosb
.frac_part:
    mov al, [rsi + rcx]
    stosb
    inc rcx
    cmp rcx, r9
    jle .frac_part
    jmp .finish
.small:                         ; fixed, k < 0: 0.000ddd
    mov ax, '0.'
    stosw
    mov rcx, rbx
    not rcx                     ; -k - 1 zeros
    mov al, '0'
    rep stosb
    xor ecx, ecx
.small_digits:
    mov al, [rsi + rcx]
    stosb
    inc rcx
    cmp rcx, r9
    jle .small_digits
    jmp .finish
.scientific:                    ; d[.ddd]e+XX
    mov al, [rsi]
    stosb
    test r9, r9
    jz .exponent
    mov al, '.'
    stosb
    mov ecx, 1
.sci_digits:
    mov al, [rsi + rcx]
    stosb
    inc rcx
    cmp rcx, r9
    jle .sci_digits
.exponent:
    mov al, 'e'
    stosb
    mov rax, rbx
    test rax, rax
    jns .exp_sign
    neg rax
    mov byte [rdi], '-'
    jmp .exp_sign_done
.exp_sign:
    mov byte [rdi], '+'
.exp_sign_done:
    inc rdi
    cmp rax, 100
    jb .two_digits
    xor edx, edx
    mov r8, 100
    div r8                      ; three digits: hundreds first
    add al, '0'
    stosb
    mov rax, rdx
.two_digits:
    xor edx, edx
    mov r8, 10
    div r8
    add al, '0'
    stosb
    lea rax, [rdx + '0']
    stosb
.finish:
    lea rax, [outbuf]
    sub rdi, rax
    mov rax, rdi
    ret

%ifndef WINDOWS
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
