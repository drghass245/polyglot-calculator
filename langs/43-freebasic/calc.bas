' Basic calculator: REPL, or batch mode with --batch / piped stdin.

Dim Shared s As String       ' expression being parsed
Dim Shared p As Integer      ' current position (1-based)
Dim Shared errMsg As String  ' first error, or ""
Dim Shared depth As Integer  ' open ( + unary signs + pending ^
Const MAX_LEN = 1000         ' longer lines are a syntax error
Const MAX_DEPTH = 100        ' deeper nesting is a syntax error

Sub Fail(ByVal msg As String)
    If errMsg = "" Then errMsg = msg
End Sub

Sub Nest(ByVal amount As Integer)
    depth += amount
    If depth > MAX_DEPTH Then Fail("syntax")
End Sub

Function IsFinite(ByVal v As Double) As Boolean
    Return v = v AndAlso Abs(v) <= 1.7976931348623157e308
End Function

Function PeekChar() As String
    While p <= Len(s) AndAlso (Mid(s, p, 1) = " " OrElse Mid(s, p, 1) = Chr(9))
        p += 1
    Wend
    If p <= Len(s) Then Return Mid(s, p, 1) Else Return ""
End Function

Function IsDigitAt(ByVal i As Integer) As Boolean
    Return i <= Len(s) AndAlso Mid(s, i, 1) >= "0" AndAlso Mid(s, i, 1) <= "9"
End Function

' Exact remainder with the sign of the dividend, like C fmod: subtract |y|*2^k for k = n..0
Function ExactFmod(ByVal x As Double, ByVal y As Double) As Double
    Dim As Double a = Abs(x), b = Abs(y)
    If Not IsFinite(a) Then Return a - a
    If a < b Then Return x
    Dim As Integer k = 0
    While b * 2 ^ (k + 1) <= a
        k += 1
    Wend
    For i As Integer = k To 0 Step -1
        If a >= b * 2 ^ i Then a -= b * 2 ^ i
    Next
    If x < 0 Then Return -a Else Return a
End Function

Declare Function Expr() As Double
Declare Function Unary() As Double

Function Primary() As Double
    Dim As String c = PeekChar()
    If c = "(" Then
        p += 1
        Nest(1)
        Dim As Double v = Expr()
        If PeekChar() = ")" Then p += 1 Else Fail("syntax")
        Nest(-1)
        Return v
    End If
    If IsDigitAt(p) OrElse (CBool(c = ".") AndAlso IsDigitAt(p + 1)) Then
        Dim As Integer start = p
        While IsDigitAt(p)
            p += 1
        Wend
        If p <= Len(s) AndAlso Mid(s, p, 1) = "." Then p += 1
        While IsDigitAt(p)
            p += 1
        Wend
        Dim As Double v = Val(Mid(s, start, p - start))
        If Not IsFinite(v) Then Fail("math") ' too big for a double
        Return v
    End If
    Fail("syntax")
    Return 0
End Function

Function Power() As Double ' ^ (right-associative)
    Dim As Double b = Primary()
    If PeekChar() <> "^" Then Return b
    p += 1
    Nest(1)
    Dim As Double e = Unary()
    Nest(-1)
    Dim As Double r
    If e = 0 Then
        r = 1
    ElseIf b = 0 Then
        If e < 0 Then Fail("math")
        r = 0
    ElseIf b < 0 Then
        If e <> Fix(e) Then
            Fail("math")
            Return 0
        End If
        r = (-b) ^ e
        If e - 2 * Fix(e / 2) <> 0 Then r = -r
    Else
        r = b ^ e
    End If
    If Not IsFinite(r) Then Fail("math")
    Return r
End Function

Function Unary() As Double ' - +
    If PeekChar() = "-" Then
        p += 1
        Nest(1)
        Dim As Double v = Unary()
        Nest(-1)
        Return -v
    ElseIf PeekChar() = "+" Then
        p += 1
        Nest(1)
        Dim As Double v = Unary()
        Nest(-1)
        Return v
    End If
    Return Power()
End Function

Function Term() As Double ' * / %
    Dim As Double v = Unary()
    Dim As String c = PeekChar()
    While c = "*" OrElse c = "/" OrElse c = "%"
        p += 1
        Dim As Double r = Unary()
        If c = "*" Then
            v *= r
        ElseIf r = 0 Then
            Fail("division by zero")
        ElseIf c = "/" Then
            v /= r
        Else
            v = ExactFmod(v, r)
        End If
        c = PeekChar()
    Wend
    Return v
End Function

Function Expr() As Double ' + -
    Dim As Double v = Term()
    Dim As String c = PeekChar()
    While c = "+" OrElse c = "-"
        p += 1
        If c = "+" Then v += Term() Else v -= Term()
        c = PeekChar()
    Wend
    Return v
End Function

' ---------- exact digits: value = m * 2^e2, expanded with a small base-10^9 big number ----------

Dim Shared big(0 To 200) As ULong
Dim Shared bigLen As Integer

Sub BigMulSmall(ByVal f As ULong)
    Dim As ULongInt carry = 0, t
    For i As Integer = 0 To bigLen - 1
        t = CULngInt(big(i)) * f + carry
        big(i) = t Mod 1000000000
        carry = t \ 1000000000
    Next
    While carry > 0
        big(bigLen) = carry Mod 1000000000
        carry \= 1000000000
        bigLen += 1
    Wend
End Sub

Function BigToStr() As String
    Dim As String r = Str(big(bigLen - 1))
    For i As Integer = bigLen - 2 To 0 Step -1
        r &= Right("000000000" & Str(big(i)), 9)
    Next
    Return r
End Function

' Same output as C printf("%.12g"): exact digits, rounded to 12, ties to even.
Function Format12(ByVal v As Double) As String
    If v = 0 Then Return "0"
    Dim As Double a = Abs(v)
    Dim As ULongInt bits = *CPtr(ULongInt Ptr, @a)
    Dim As ULongInt m = bits And &hFFFFFFFFFFFFFull
    Dim As Integer e2 = CInt(bits Shr 52)
    If e2 = 0 Then
        e2 = -1074
    Else
        m = m Or (1ull Shl 52)
        e2 -= 1075
    End If
    big(0) = m Mod 1000000000
    big(1) = m \ 1000000000
    bigLen = IIf(big(1) = 0, 1, 2)
    If e2 >= 0 Then
        For i As Integer = 1 To e2 : BigMulSmall(2) : Next
    Else
        For i As Integer = 1 To -e2 : BigMulSmall(5) : Next
    End If
    Dim As String digits = BigToStr()
    Dim As Integer ex = Len(digits) - 1 + IIf(e2 < 0, e2, 0)
    Dim As String d
    If Len(digits) > 12 Then
        Dim As LongInt head = ValLng(Left(digits, 12))
        Dim As String rest = Mid(digits, 13)
        Dim As String half = "5" & String(Len(rest) - 1, "0")
        If rest > half OrElse (rest = half AndAlso (head Mod 2) = 1) Then head += 1
        If head >= 1000000000000ll Then
            head \= 10
            ex += 1
        End If
        d = Str(head)
    Else
        d = digits
    End If
    While Len(d) > 1 AndAlso Right(d, 1) = "0"
        d = Left(d, Len(d) - 1)
    Wend
    Dim As String sign = IIf(v < 0, "-", "")
    If ex < -4 OrElse ex >= 12 Then
        Dim As String mant = Left(d, 1)
        If Len(d) > 1 Then mant &= "." & Mid(d, 2)
        Return sign & mant & "e" & IIf(ex < 0, "-", "+") & Right("0" & Str(Abs(ex)), IIf(Abs(ex) >= 100, 3, 2))
    ElseIf ex < 0 Then
        Return sign & "0." & String(-ex - 1, "0") & d
    ElseIf Len(d) <= ex + 1 Then
        Return sign & d & String(ex + 1 - Len(d), "0")
    Else
        Return sign & Left(d, ex + 1) & "." & Mid(d, ex + 2)
    End If
End Function

Function Evaluate(ByVal text As String) As String
    s = text
    p = 1
    errMsg = ""
    depth = 0
    Dim As Double v = Expr()
    If PeekChar() <> "" Then Fail("syntax")
    If errMsg = "" AndAlso Not IsFinite(v) Then Fail("math")
    If errMsg <> "" Then Return "Error: " & errMsg
    Return Format12(v + 0) ' + 0 turns -0 into 0
End Function

' True if text has a byte other than digits, + - * / % ^ ( ) . space and tab (NUL included).
Function HasBadByte(ByRef text As String) As Boolean
    For i As Integer = 0 To Len(text) - 1
        Dim As Integer c = text[i]
        If c = 0 OrElse InStr("0123456789+-*/%^(). " & Chr(9), Chr(c)) = 0 Then Return True
    Next
    Return False
End Function

' ---------- main loop ----------

Dim As Boolean interactive = True
For i As Integer = 1 To __FB_ARGC__ - 1
    If Command(i) = "--batch" Then interactive = False
Next
If interactive Then Print "Calculator (FreeBASIC). Type an expression, q to quit."
Dim As String lin
Dim As Integer f = FreeFile
Open Cons For Input As #f
Do
    If interactive Then Print "> ";
    If EOF(f) Then Exit Do
    Line Input #f, lin
    If Right(lin, 1) = Chr(13) Then lin = Left(lin, Len(lin) - 1) ' Windows line ending
    Dim As String w = Trim(lin, Any " " & Chr(9))
    If interactive AndAlso CBool(w = "q" OrElse w = "quit" OrElse w = "exit") Then Exit Do
    Dim As Boolean bad = Len(lin) > MAX_LEN OrElse HasBadByte(lin)
    If w = "" Then
    ElseIf bad Then
        Print "Error: syntax"
    Else
        Print Evaluate(lin)
    End If
Loop
Close #f
