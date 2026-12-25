' Basic calculator: REPL, or batch mode with --batch / piped stdin.
Imports System.Globalization
Imports System.IO
Imports System.Text
Imports System.Text.RegularExpressions

Module Calc

    Class CalcError
        Inherits Exception
        Public Sub New(message As String)
            MyBase.New(message)
        End Sub
    End Class

    Private tokens As List(Of String)
    Private pos As Integer
    Private depth As Integer
    Private Const MaxLen As Integer = 1000   ' longer lines are a syntax error
    Private Const MaxDepth As Integer = 100  ' deeper nesting of ( unary-signs ^ is a syntax error

    Private Sub Nest(innerStep As Integer)
        depth += innerStep
        If depth > MaxDepth Then Throw New CalcError("syntax")
    End Sub

    Private Function Peek() As String
        Return If(pos < tokens.Count, tokens(pos), "")
    End Function

    Private Function Take() As String
        Dim t = Peek()
        pos += 1
        Return t
    End Function

    Private Function Expr() As Double ' + -
        Dim v = Term()
        While Peek() = "+" OrElse Peek() = "-"
            If Take() = "+" Then v += Term() Else v -= Term()
        End While
        Return v
    End Function

    Private Function Term() As Double ' * / %
        Dim v = Unary()
        While Peek() = "*" OrElse Peek() = "/" OrElse Peek() = "%"
            Dim op = Take()
            Dim r = Unary()
            If op = "*" Then
                v *= r
            ElseIf r = 0 Then
                Throw New CalcError("division by zero")
            ElseIf op = "/" Then
                v /= r
            Else
                v = v Mod r ' VB Mod on Double has the sign of the dividend, like fmod
            End If
        End While
        Return v
    End Function

    Private Function Unary() As Double ' - +
        If Peek() = "-" OrElse Peek() = "+" Then
            Dim neg = Take() = "-"
            Nest(1)
            Dim v = Unary()
            Nest(-1)
            Return If(neg, -v, v)
        End If
        Return Power()
    End Function

    Private Function Power() As Double ' ^ (right-associative)
        Dim b = Primary()
        If Peek() <> "^" Then Return b
        Take()
        Nest(1)
        Dim x = Unary()
        Nest(-1)
        Dim r = Math.Pow(b, x)
        If Not Double.IsFinite(r) Then Throw New CalcError("math")
        Return r
    End Function

    Private Function Primary() As Double
        Dim t = Take()
        If t = "(" Then
            Nest(1)
            Dim v = Expr()
            If Take() <> ")" Then Throw New CalcError("syntax")
            Nest(-1)
            Return v
        End If
        If Regex.IsMatch(t, "^([0-9]+\.?[0-9]*|\.[0-9]+)$") Then
            Dim v = Double.Parse(t, CultureInfo.InvariantCulture)
            If Double.IsInfinity(v) Then Throw New CalcError("math") ' too big for a double
            Return v
        End If
        Throw New CalcError("syntax")
    End Function

    Function Evaluate(text As String) As String
        If text.Length > MaxLen OrElse Not Regex.IsMatch(text, "^[0-9+\-*/%^(). \t]*\z") Then Return "Error: syntax"
        tokens = Regex.Matches(text, "[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]").Select(Function(m) m.Value).ToList()
        pos = 0
        depth = 0
        Try
            Dim v = Expr()
            If pos < tokens.Count Then Throw New CalcError("syntax")
            If Not Double.IsFinite(v) Then Throw New CalcError("math")
            Return Format(v)
        Catch e As CalcError
            Return "Error: " & e.Message
        End Try
    End Function

    ' Same output as C printf("%.12g").
    Function Format(v As Double) As String
        If v = 0 Then Return "0"
        Dim inv = CultureInfo.InvariantCulture
        Dim s = v.ToString("E11", inv) ' d.dddddddddddE+ddd
        Dim e = s.IndexOf("E"c)
        Dim exp = Integer.Parse(s.Substring(e + 1), inv)
        If exp < -4 OrElse exp >= 12 Then
            Return s.Substring(0, e).TrimEnd("0"c).TrimEnd("."c) & "e" & If(exp < 0, "-", "+") & Math.Abs(exp).ToString("00")
        End If
        s = v.ToString("F" & (11 - exp), inv)
        Return If(s.Contains("."), s.TrimEnd("0"c).TrimEnd("."c), s)
    End Function

    ' Latin-1: one char per byte, so invalid UTF-8 cannot throw. Lines end at LF only; one trailing CR is dropped.
    Private Function ReadLine8859(input As StreamReader) As String
        Dim sb As New StringBuilder()
        Dim c = input.Read()
        If c < 0 Then Return Nothing
        While c >= 0 AndAlso c <> 10
            sb.Append(ChrW(c))
            c = input.Read()
        End While
        If sb.Length > 0 AndAlso sb(sb.Length - 1) = ChrW(13) Then sb.Length -= 1
        Return sb.ToString()
    End Function

    Sub Main(args As String())
        Dim interactive = Not Console.IsInputRedirected AndAlso Not args.Contains("--batch")
        If interactive Then Console.Write("Calculator (Visual Basic). Type an expression, q to quit." & vbLf & "> ")
        Dim input As New StreamReader(Console.OpenStandardInput(), Encoding.Latin1)
        Do
            Dim line = ReadLine8859(input)
            If line Is Nothing Then Exit Do
            If interactive AndAlso {"q", "quit", "exit"}.Contains(line.Trim(" "c, vbTab)) Then Exit Do
            If line.Trim(" "c, vbTab) <> "" Then Console.Write(Evaluate(line) & vbLf)
            If interactive Then Console.Write("> ")
        Loop
    End Sub

End Module
