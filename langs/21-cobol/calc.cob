      >>SOURCE FORMAT FREE
*> Basic calculator: REPL, or batch mode with --batch (GnuCOBOL).
*> COBOL has no natural recursion, so the parser is an iterative shunting-yard
*> with a value stack and an operator stack. Numbers are COMP-2 (IEEE double).
*> Operators on the stack: + - * / % ^, "u" (unary minus), "p" (unary plus), "(".
*> Limits: lines over 1000 bytes, bytes outside CALC-CHAR and nesting deeper than
*> 100 are syntax errors; a literal too big for a double is a math error.
IDENTIFICATION DIVISION.
PROGRAM-ID. calc.

ENVIRONMENT DIVISION.
CONFIGURATION SECTION.
SPECIAL-NAMES.
    CLASS CALC-CHAR IS "0123456789+-*/%^(). ".
INPUT-OUTPUT SECTION.
FILE-CONTROL.
    SELECT IN-FILE ASSIGN TO KEYBOARD
        ORGANIZATION IS LINE SEQUENTIAL
        FILE STATUS IS IN-STATUS.

DATA DIVISION.
FILE SECTION.
FD IN-FILE
    RECORD IS VARYING IN SIZE FROM 1 TO 4096 DEPENDING ON REC-LEN.
01 IN-REC                PIC X(4096).

WORKING-STORAGE SECTION.
01 IN-STATUS             PIC XX.
01 REC-LEN               PIC 9(5) COMP.
01 LONG-LINE             PIC 9 VALUE 0.      *> 1 while skipping the chunks of an overlong line
01 NONBLANK              PIC 9 VALUE 0.
01 ARGS                  PIC X(256).
01 INTERACTIVE           PIC 9 VALUE 1.
01 AT-EOF                PIC 9 VALUE 0.
01 WORD                  PIC X(16).

01 EXPR                  PIC X(4096).
01 ELEN                  PIC 9(5) COMP.
01 POS                   PIC 9(5) COMP.
01 C                     PIC X.
01 NEXT-C                PIC X.
01 EXPECT                PIC 9.
01 DONE                  PIC 9.
01 ERR                   PIC X(20).

01 SIG-TXT              PIC X(30).          *> first 30 significant digits of a literal
01 SIG-LEN               PIC 99 COMP.
01 SIG-N                 PIC 9(30).
01 E10                   PIC S9(5) COMP.     *> literal = SIG-N * 10 ** E10
01 STEP-E                PIC S9(5) COMP.
01 DIGIT                 PIC 9.
01 IN-FRAC               PIC 9.
01 DEP                   PIC 9(4) COMP.      *> nesting depth: ( u p ^ on the operator stack

01 VAL-STACK.
   05 VAL                USAGE COMP-2 OCCURS 512.
01 VTOP                  PIC 9(4) COMP.
01 OP-STACK.
   05 OP                 PIC X OCCURS 512.
01 OTOP                  PIC 9(4) COMP.
01 TOP-OP                PIC X.
01 P-TOP                 PIC 9.
01 P-C                   PIC 9.

01 L                     USAGE COMP-2.
01 R                     USAGE COMP-2.
01 RES                   USAGE COMP-2.
01 FA                    USAGE COMP-2.
01 FB                    USAGE COMP-2.
01 FS                    USAGE COMP-2.
01 FLG                   USAGE COMP-2.
01 TT                    USAGE COMP-2.
01 FK                    PIC S9(5) COMP.
01 TWO-K                 USAGE COMP-2.

01 V                     USAGE COMP-2.
01 A                     USAGE COMP-2.
01 EX                    PIC S9(5) COMP.
01 SC                    PIC S9(5) COMP.
01 N                     PIC 9(14).
01 N-DIGITS              PIC 9(12).
01 D                     PIC X(12).
01 DLEN                  PIC 99 COMP.
01 EX-ABS                PIC 9(3).
01 EX-TXT                PIC X(3).
01 I                     PIC 9(4) COMP.
01 OUT-TXT               PIC X(64).
01 OUT-PTR               PIC 9(3) COMP.
01 ZEROS-TXT             PIC X(12) VALUE ALL "0".

PROCEDURE DIVISION.
MAIN.
    ACCEPT ARGS FROM COMMAND-LINE
    IF ARGS(1:7) = "--batch"
        MOVE 0 TO INTERACTIVE
    END-IF
    OPEN INPUT IN-FILE
    IF INTERACTIVE = 1
        DISPLAY "Calculator (COBOL). Type an expression, q to quit."
        DISPLAY "> " WITH NO ADVANCING
    END-IF
    PERFORM UNTIL AT-EOF = 1
        READ IN-FILE
            AT END MOVE 1 TO AT-EOF
            NOT AT END PERFORM HANDLE-LINE
        END-READ
    END-PERFORM
    CLOSE IN-FILE
    STOP RUN.

HANDLE-LINE.
    *> The runtime drops the CR of CR LF itself. A line longer than the record comes as
    *> several chunks (status 06 for all but the last): they are skipped, one error at the end.
    IF IN-STATUS = "06" OR LONG-LINE = 1
        PERFORM SKIP-CHUNK
        EXIT PARAGRAPH
    END-IF
    IF REC-LEN > 0
        INSPECT IN-REC(1:REC-LEN) REPLACING ALL X"09" BY SPACE
        MOVE FUNCTION TRIM(IN-REC(1:REC-LEN)) TO WORD
    ELSE
        MOVE SPACES TO WORD
    END-IF
    IF INTERACTIVE = 1 AND (WORD = "q" OR WORD = "quit" OR WORD = "exit")
        MOVE 1 TO AT-EOF
        EXIT PARAGRAPH
    END-IF
    IF REC-LEN > 0 AND IN-REC(1:REC-LEN) NOT = SPACES
        IF REC-LEN > 1000 OR IN-REC(1:REC-LEN) IS NOT CALC-CHAR
            DISPLAY "Error: syntax"
        ELSE
            MOVE IN-REC(1:REC-LEN) TO EXPR
            MOVE REC-LEN TO ELEN
            PERFORM EVALUATE-EXPR
            DISPLAY FUNCTION TRIM(OUT-TXT)
        END-IF
    END-IF
    IF INTERACTIVE = 1
        DISPLAY "> " WITH NO ADVANCING
    END-IF.

SKIP-CHUNK.
    IF LONG-LINE = 0
        MOVE 1 TO LONG-LINE
        MOVE 0 TO NONBLANK
    END-IF
    IF REC-LEN > 0
        INSPECT IN-REC(1:REC-LEN) REPLACING ALL X"09" BY SPACE
        IF IN-REC(1:REC-LEN) NOT = SPACES
            MOVE 1 TO NONBLANK
        END-IF
    END-IF
    IF IN-STATUS NOT = "06"             *> last chunk of the line
        MOVE 0 TO LONG-LINE
        IF NONBLANK = 1
            DISPLAY "Error: syntax"
        END-IF
        IF INTERACTIVE = 1
            DISPLAY "> " WITH NO ADVANCING
        END-IF
    END-IF.

*> ---------- parser ----------

EVALUATE-EXPR.
    MOVE 1 TO POS
    MOVE 1 TO EXPECT
    MOVE 0 TO DONE VTOP OTOP DEP
    MOVE SPACES TO ERR
    PERFORM UNTIL DONE = 1 OR ERR NOT = SPACES
        PERFORM UNTIL POS > ELEN OR EXPR(POS:1) NOT = SPACE
            ADD 1 TO POS
        END-PERFORM
        IF POS > ELEN
            MOVE "E" TO C              *> end of input
        ELSE
            MOVE EXPR(POS:1) TO C
        END-IF
        IF POS < ELEN
            MOVE EXPR(POS + 1:1) TO NEXT-C
        ELSE
            MOVE SPACE TO NEXT-C
        END-IF
        IF EXPECT = 1
            PERFORM READ-OPERAND
        ELSE
            PERFORM READ-OPERATOR
        END-IF
    END-PERFORM
    IF ERR NOT = SPACES
        MOVE SPACES TO OUT-TXT
        STRING "Error: " DELIMITED BY SIZE ERR DELIMITED BY "  " INTO OUT-TXT
    ELSE
        MOVE VAL(1) TO V
        PERFORM FORMAT-12
    END-IF.

READ-OPERAND.
    EVALUATE TRUE
        WHEN C IS NUMERIC OR (C = "." AND NEXT-C IS NUMERIC)
            PERFORM READ-NUMBER
        WHEN C = "(" OR C = "-" OR C = "+"
            PERFORM PUSH-NESTED
            IF ERR = SPACES
                EVALUATE C
                    WHEN "(" MOVE "(" TO OP(OTOP)
                    WHEN "-" MOVE "u" TO OP(OTOP)
                    WHEN "+" MOVE "p" TO OP(OTOP)       *> unary plus: only counts as nesting
                END-EVALUATE
                ADD 1 TO POS
            END-IF
        WHEN OTHER
            MOVE "syntax" TO ERR
    END-EVALUATE.

*> Keeps the first 30 significant digits as an integer SIG-N and counts the rest in E10,
*> so a literal of any length (up to 1000 digits) is SIG-N * 10 ** E10.
READ-NUMBER.
    MOVE 0 TO SIG-LEN E10 IN-FRAC
    PERFORM UNTIL POS > ELEN
        IF EXPR(POS:1) = "." AND IN-FRAC = 0
            MOVE 1 TO IN-FRAC
        ELSE
            IF EXPR(POS:1) IS NOT NUMERIC
                EXIT PERFORM
            END-IF
            MOVE EXPR(POS:1) TO DIGIT
            IF SIG-LEN < 30
                IF IN-FRAC = 1
                    SUBTRACT 1 FROM E10
                END-IF
                IF SIG-LEN > 0 OR DIGIT NOT = 0
                    ADD 1 TO SIG-LEN
                    MOVE EXPR(POS:1) TO SIG-TXT(SIG-LEN:1)
                END-IF
            ELSE
                IF IN-FRAC = 0
                    ADD 1 TO E10
                END-IF
            END-IF
        END-IF
        ADD 1 TO POS
    END-PERFORM
    ADD 1 TO VTOP
    MOVE 0 TO VAL(VTOP)
    IF SIG-LEN > 0 AND SIG-LEN + E10 > 309
        MOVE "math" TO ERR              *> too big for a double
    END-IF
    IF SIG-LEN > 0 AND SIG-LEN + E10 > -330 AND ERR = SPACES
        MOVE SIG-TXT(1:SIG-LEN) TO SIG-N
        PERFORM SCALE-LITERAL
    END-IF
    MOVE 0 TO EXPECT.

*> VAL(VTOP) = SIG-N * 10 ** E10 in steps of at most 10 ** 30 (the decimal division
*> of GnuCOBOL gives 0 for a bigger quotient scale).
SCALE-LITERAL.
    IF E10 >= 0
        MOVE E10 TO STEP-E
        IF STEP-E > 30
            MOVE 30 TO STEP-E
        END-IF
        COMPUTE VAL(VTOP) = SIG-N * 10 ** STEP-E ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
        SUBTRACT STEP-E FROM E10
        PERFORM UNTIL E10 = 0 OR ERR NOT = SPACES
            MOVE E10 TO STEP-E
            IF STEP-E > 30
                MOVE 30 TO STEP-E
            END-IF
            COMPUTE VAL(VTOP) = VAL(VTOP) * 10 ** STEP-E ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
            SUBTRACT STEP-E FROM E10
        END-PERFORM
    ELSE
        COMPUTE STEP-E = 0 - E10
        IF STEP-E > 30
            MOVE 30 TO STEP-E
        END-IF
        COMPUTE VAL(VTOP) = SIG-N / 10 ** STEP-E
        ADD STEP-E TO E10
        PERFORM UNTIL E10 = 0
            COMPUTE STEP-E = 0 - E10
            IF STEP-E > 30
                MOVE 30 TO STEP-E
            END-IF
            COMPUTE VAL(VTOP) = VAL(VTOP) / 10 ** STEP-E
            ADD STEP-E TO E10
        END-PERFORM
    END-IF.

*> One more level of ( u p ^ : OTOP is raised for the caller to store the operator.
PUSH-NESTED.
    IF DEP >= 100
        MOVE "syntax" TO ERR
    ELSE
        ADD 1 TO DEP
        ADD 1 TO OTOP
    END-IF.

READ-OPERATOR.
    EVALUATE TRUE
        WHEN C = "+" OR C = "-" OR C = "*" OR C = "/" OR C = "%" OR C = "^"
            *> apply stacked operators that bind tighter (or equally, if left-associative)
            PERFORM PRECEDENCE-C
            PERFORM UNTIL OTOP = 0 OR ERR NOT = SPACES
                MOVE OP(OTOP) TO TOP-OP
                PERFORM PRECEDENCE-TOP
                IF TOP-OP = "(" OR P-TOP < P-C OR (P-TOP = P-C AND C = "^")
                    EXIT PERFORM
                END-IF
                PERFORM APPLY-TOP
            END-PERFORM
            IF ERR = SPACES
                IF C = "^"
                    PERFORM PUSH-NESTED
                ELSE
                    ADD 1 TO OTOP
                END-IF
            END-IF
            IF ERR = SPACES
                MOVE C TO OP(OTOP)
                MOVE 1 TO EXPECT
                ADD 1 TO POS
            END-IF
        WHEN C = ")"
            PERFORM UNTIL OTOP = 0 OR OP(OTOP) = "(" OR ERR NOT = SPACES
                PERFORM APPLY-TOP
            END-PERFORM
            IF ERR = SPACES
                IF OTOP = 0
                    MOVE "syntax" TO ERR
                ELSE
                    SUBTRACT 1 FROM OTOP
                    SUBTRACT 1 FROM DEP
                    ADD 1 TO POS
                END-IF
            END-IF
        WHEN C = "E"
            PERFORM UNTIL OTOP = 0 OR ERR NOT = SPACES
                IF OP(OTOP) = "("
                    MOVE "syntax" TO ERR
                ELSE
                    PERFORM APPLY-TOP
                END-IF
            END-PERFORM
            MOVE 1 TO DONE
        WHEN OTHER
            MOVE "syntax" TO ERR
    END-EVALUATE.

PRECEDENCE-C.
    EVALUATE C
        WHEN "+" WHEN "-" MOVE 1 TO P-C
        WHEN "*" WHEN "/" WHEN "%" MOVE 2 TO P-C
        WHEN "^" MOVE 4 TO P-C
    END-EVALUATE.

PRECEDENCE-TOP.
    EVALUATE TOP-OP
        WHEN "+" WHEN "-" MOVE 1 TO P-TOP
        WHEN "*" WHEN "/" WHEN "%" MOVE 2 TO P-TOP
        WHEN "u" WHEN "p" MOVE 3 TO P-TOP
        WHEN "^" MOVE 4 TO P-TOP
        WHEN OTHER MOVE 0 TO P-TOP
    END-EVALUATE.

APPLY-TOP.
    MOVE OP(OTOP) TO TOP-OP
    SUBTRACT 1 FROM OTOP
    IF TOP-OP = "u" OR TOP-OP = "p" OR TOP-OP = "^"
        SUBTRACT 1 FROM DEP
    END-IF
    IF TOP-OP = "u"
        COMPUTE VAL(VTOP) = 0 - VAL(VTOP)
        EXIT PARAGRAPH
    END-IF
    IF TOP-OP = "p"
        EXIT PARAGRAPH
    END-IF
    MOVE VAL(VTOP) TO R
    SUBTRACT 1 FROM VTOP
    MOVE VAL(VTOP) TO L
    EVALUATE TOP-OP
        WHEN "+" COMPUTE RES = L + R ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
        WHEN "-" COMPUTE RES = L - R ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
        WHEN "*" COMPUTE RES = L * R ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
        WHEN "/"
            IF R = 0
                MOVE "division by zero" TO ERR
            ELSE
                COMPUTE RES = L / R ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
            END-IF
        WHEN "%"
            IF R = 0
                MOVE "division by zero" TO ERR
            ELSE
                PERFORM EXACT-FMOD
            END-IF
        WHEN "^" PERFORM POWER-OP
    END-EVALUATE
    MOVE RES TO VAL(VTOP).

POWER-OP.
    EVALUATE TRUE
        WHEN R = 0
            MOVE 1 TO RES
        WHEN L = 0 AND R < 0
            MOVE "math" TO ERR
        WHEN L = 0
            MOVE 0 TO RES
        WHEN L < 0 AND R NOT = FUNCTION INTEGER-PART(R)
            MOVE "math" TO ERR                 *> would be a complex number
        WHEN OTHER
            PERFORM POWER-GENERAL
    END-EVALUATE.

*> L ** R for L, R nonzero. GnuCOBOL computes an integer power exactly, which takes forever
*> (or crashes) for a huge exponent, so results that cannot be a double are found first
*> from log10: T = R * log10 |L| is the decimal exponent of the result.
POWER-GENERAL.
    COMPUTE FA = FUNCTION ABS(L)
    COMPUTE FLG = FUNCTION LOG10(FA)
    IF FLG = 0                          *> |L| = 1
        MOVE 1 TO RES
        PERFORM NEGATE-IF-ODD
        EXIT PARAGRAPH
    END-IF
    COMPUTE FB = FUNCTION LOG10(FUNCTION ABS(R)) + FUNCTION LOG10(FUNCTION ABS(FLG))
    IF FB > 3                           *> |T| > 1000
        IF (R > 0 AND FLG > 0) OR (R < 0 AND FLG < 0)
            MOVE "math" TO ERR
        ELSE
            MOVE 0 TO RES
        END-IF
        EXIT PARAGRAPH
    END-IF
    COMPUTE TT = R * FLG
    EVALUATE TRUE
        WHEN TT > 309
            MOVE "math" TO ERR
        WHEN TT < -330
            MOVE 0 TO RES
        WHEN R = FUNCTION INTEGER-PART(R) AND FUNCTION ABS(R) > 1000
            COMPUTE RES = FUNCTION EXP(R * FUNCTION LOG(FA))
            PERFORM NEGATE-IF-ODD
        WHEN OTHER
            COMPUTE RES = L ** R ON SIZE ERROR MOVE "math" TO ERR END-COMPUTE
    END-EVALUATE.

NEGATE-IF-ODD.
    IF L < 0 AND FUNCTION ABS(R) < 9007199254740992 AND FUNCTION REM(R, 2) NOT = 0
        COMPUTE RES = 0 - RES
    END-IF.

*> Exact remainder with the sign of the dividend, like C fmod:
*> subtract |R| * 2^K for K = n..0; every subtraction is exact.
EXACT-FMOD.
    COMPUTE FA = FUNCTION ABS(L)
    COMPUTE FB = FUNCTION ABS(R)
    IF FA < FB
        MOVE L TO RES
        EXIT PARAGRAPH
    END-IF
    MOVE 0 TO FK
    MOVE FB TO TWO-K
    PERFORM UNTIL TWO-K * 2 > FA
        COMPUTE TWO-K = TWO-K * 2
        ADD 1 TO FK
    END-PERFORM
    PERFORM UNTIL FK < 0
        IF FA >= TWO-K
            COMPUTE FA = FA - TWO-K
        END-IF
        COMPUTE TWO-K = TWO-K / 2
        SUBTRACT 1 FROM FK
    END-PERFORM
    IF L < 0
        COMPUTE RES = 0 - FA
    ELSE
        MOVE FA TO RES
    END-IF.

*> ---------- output like C printf("%.12g") ----------

FORMAT-12.
    MOVE SPACES TO OUT-TXT
    MOVE 1 TO OUT-PTR
    IF V = 0
        MOVE "0" TO OUT-TXT
        EXIT PARAGRAPH
    END-IF
    IF V < 0
        STRING "-" DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
    END-IF
    COMPUTE A = FUNCTION ABS(V)
    COMPUTE EX = FUNCTION INTEGER(FUNCTION LOG10(A))
    *> N = A * 10^(11 - EX) rounded half to even must have exactly 12 digits
    PERFORM WITH TEST AFTER UNTIL N >= 100000000000 AND N < 1000000000000
        COMPUTE SC = 11 - EX
        IF SC >= 0
            COMPUTE N ROUNDED MODE IS NEAREST-EVEN = A * (10 ** SC)
        ELSE
            COMPUTE N ROUNDED MODE IS NEAREST-EVEN = A / (10 ** (0 - SC))
        END-IF
        IF N >= 1000000000000
            ADD 1 TO EX
        END-IF
        IF N < 100000000000
            SUBTRACT 1 FROM EX
        END-IF
    END-PERFORM
    MOVE N TO N-DIGITS
    MOVE N-DIGITS TO D
    MOVE 12 TO DLEN
    PERFORM UNTIL DLEN = 1 OR D(DLEN:1) NOT = "0"
        SUBTRACT 1 FROM DLEN
    END-PERFORM
    EVALUATE TRUE
        WHEN EX < -4 OR EX >= 12
            STRING D(1:1) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            IF DLEN > 1
                STRING "." D(2:DLEN - 1) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            END-IF
            IF EX < 0
                STRING "e-" DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            ELSE
                STRING "e+" DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            END-IF
            COMPUTE EX-ABS = FUNCTION ABS(EX)
            MOVE EX-ABS TO EX-TXT
            IF EX-ABS < 100
                STRING EX-TXT(2:2) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            ELSE
                STRING EX-TXT DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            END-IF
        WHEN EX < 0
            STRING "0." DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            IF EX < -1
                STRING ZEROS-TXT(1:0 - EX - 1) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
            END-IF
            STRING D(1:DLEN) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
        WHEN DLEN <= EX + 1
            STRING D(1:EX + 1) DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
        WHEN OTHER
            STRING D(1:EX + 1) "." D(EX + 2:DLEN - EX - 1)
                DELIMITED BY SIZE INTO OUT-TXT WITH POINTER OUT-PTR
    END-EVALUATE.
