<?xml version="1.0" encoding="UTF-8"?>
<!--
  Basic calculator in XSLT 3.0 (Saxon-HE). Every line of the hex dump $file is one expression.
  XSLT cannot read the keyboard by itself: run.sh / run.bat only save the input to a file,
  as a hex dump (bytes as hex pairs) because XML cannot hold control characters or bad UTF-8.
  The parser is recursive descent over a token sequence; each function returns a map
  with the value 'v' and the position 'p' of the next token.
-->
<xsl:stylesheet version="3.0"
    xmlns:xsl="http://www.w3.org/1999/XSL/Transform"
    xmlns:xs="http://www.w3.org/2001/XMLSchema"
    xmlns:math="http://www.w3.org/2005/xpath-functions/math"
    xmlns:map="http://www.w3.org/2005/xpath-functions/map"
    xmlns:err="http://www.w3.org/2005/xqt-errors"
    xmlns:c="urn:calc"
    exclude-result-prefixes="#all">

  <xsl:output method="text"/>
  <xsl:param name="file" as="xs:string"/>

  <!-- the only bytes a line may contain: hex code -> character -->
  <xsl:variable name="allowed" as="map(xs:string, xs:string)" select="map {
      '30': '0', '31': '1', '32': '2', '33': '3', '34': '4', '35': '5', '36': '6', '37': '7',
      '38': '8', '39': '9', '2b': '+', '2d': '-', '2a': '*', '2f': '/', '25': '%', '5e': '^',
      '28': '(', '29': ')', '2e': '.', '20': ' ', '09': '&#9;' }"/>

  <xsl:template name="main">
    <xsl:variable name="bytes" select="tokenize(unparsed-text($file), '\s+')[. != '']"/>
    <xsl:for-each-group select="$bytes" group-ending-with=".[. = '0a']">
      <!-- drop the newline and one trailing CR -->
      <xsl:variable name="g" select="current-group()[not(position() = last() and . = '0a')]"/>
      <xsl:variable name="line" select="$g[not(position() = last() and . = '0d')]"/>
      <xsl:if test="exists($line[not(. = ('20', '09'))])">
        <xsl:value-of select="c:evaluate-bytes($line)"/>
        <xsl:text>&#10;</xsl:text>
      </xsl:if>
    </xsl:for-each-group>
  </xsl:template>

  <xsl:function name="c:evaluate-bytes" as="xs:string">
    <xsl:param name="line" as="xs:string*"/>
    <xsl:sequence select="
        if (count($line) gt 1000 or exists($line[not(map:contains($allowed, .))])) then 'Error: syntax'
        else c:evaluate(string-join($line ! $allowed(.)))"/>
  </xsl:function>

  <xsl:function name="c:fail">
    <xsl:param name="msg" as="xs:string"/>
    <xsl:sequence select="error(xs:QName('c:error'), $msg)"/>
  </xsl:function>

  <xsl:function name="c:evaluate" as="xs:string">
    <xsl:param name="line" as="xs:string"/>
    <xsl:variable name="t" select="analyze-string($line, '[0-9]+\.?[0-9]*|\.[0-9]+|[^ &#9;]')/*:match/string()"/>
    <xsl:try>
      <xsl:variable name="r" select="c:expr($t, 1, 0)"/>
      <xsl:if test="$r?p le count($t)"><xsl:sequence select="c:fail('syntax')"/></xsl:if>
      <xsl:sequence select="if (c:finite($r?v)) then c:format12($r?v) else c:fail('math')"/>
      <xsl:catch errors="c:error" select="'Error: ' || $err:description"/>
    </xsl:try>
  </xsl:function>

  <!-- depth + 1 for a sign, ^ or ( ; deeper than 100 is a syntax error -->
  <xsl:function name="c:nest" as="xs:integer">
    <xsl:param name="d" as="xs:integer"/>
    <xsl:sequence select="if ($d ge 100) then c:fail('syntax') else $d + 1"/>
  </xsl:function>

  <xsl:function name="c:finite" as="xs:boolean">
    <xsl:param name="v" as="xs:double"/>
    <xsl:sequence select="$v = $v and abs($v) ne xs:double('INF')"/>
  </xsl:function>

  <!-- + - -->
  <xsl:function name="c:expr" as="map(*)">
    <xsl:param name="t"/><xsl:param name="p" as="xs:integer"/><xsl:param name="d" as="xs:integer"/>
    <xsl:sequence select="c:expr-rest($t, c:term($t, $p, $d), $d)"/>
  </xsl:function>
  <xsl:function name="c:expr-rest" as="map(*)">
    <xsl:param name="t"/><xsl:param name="l" as="map(*)"/><xsl:param name="d" as="xs:integer"/>
    <xsl:variable name="op" select="$t[$l?p]"/>
    <xsl:choose>
      <xsl:when test="$op = ('+', '-')">
        <xsl:variable name="r" select="c:term($t, $l?p + 1, $d)"/>
        <xsl:sequence select="c:expr-rest($t, map {
            'v': if ($op = '+') then $l?v + $r?v else $l?v - $r?v, 'p': $r?p }, $d)"/>
      </xsl:when>
      <xsl:otherwise><xsl:sequence select="$l"/></xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <!-- * / % -->
  <xsl:function name="c:term" as="map(*)">
    <xsl:param name="t"/><xsl:param name="p" as="xs:integer"/><xsl:param name="d" as="xs:integer"/>
    <xsl:sequence select="c:term-rest($t, c:unary($t, $p, $d), $d)"/>
  </xsl:function>
  <xsl:function name="c:term-rest" as="map(*)">
    <xsl:param name="t"/><xsl:param name="l" as="map(*)"/><xsl:param name="d" as="xs:integer"/>
    <xsl:variable name="op" select="$t[$l?p]"/>
    <xsl:choose>
      <xsl:when test="$op = ('*', '/', '%')">
        <xsl:variable name="r" select="c:unary($t, $l?p + 1, $d)"/>
        <xsl:variable name="v" as="xs:double" select="
            if ($op = '*') then $l?v * $r?v
            else if ($r?v = 0) then c:fail('division by zero')
            else if ($op = '/') then $l?v div $r?v
            else $l?v mod $r?v"/> <!-- mod on doubles has the sign of the dividend, like fmod -->
        <xsl:sequence select="c:term-rest($t, map { 'v': $v, 'p': $r?p }, $d)"/>
      </xsl:when>
      <xsl:otherwise><xsl:sequence select="$l"/></xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <!-- - + -->
  <xsl:function name="c:unary" as="map(*)">
    <xsl:param name="t"/><xsl:param name="p" as="xs:integer"/><xsl:param name="d" as="xs:integer"/>
    <xsl:choose>
      <xsl:when test="$t[$p] = '-'">
        <xsl:variable name="r" select="c:unary($t, $p + 1, c:nest($d))"/>
        <xsl:sequence select="map { 'v': -$r?v, 'p': $r?p }"/>
      </xsl:when>
      <xsl:when test="$t[$p] = '+'"><xsl:sequence select="c:unary($t, $p + 1, c:nest($d))"/></xsl:when>
      <xsl:otherwise><xsl:sequence select="c:power($t, $p, $d)"/></xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <!-- ^ (right-associative) -->
  <xsl:function name="c:power" as="map(*)">
    <xsl:param name="t"/><xsl:param name="p" as="xs:integer"/><xsl:param name="d" as="xs:integer"/>
    <xsl:variable name="b" select="c:primary($t, $p, $d)"/>
    <xsl:choose>
      <xsl:when test="$t[$b?p] = '^'">
        <xsl:variable name="e" select="c:unary($t, $b?p + 1, c:nest($d))"/>
        <xsl:variable name="r" as="xs:double" select="math:pow($b?v, $e?v)"/>
        <xsl:sequence select="if (c:finite($r)) then map { 'v': $r, 'p': $e?p } else c:fail('math')"/>
      </xsl:when>
      <xsl:otherwise><xsl:sequence select="$b"/></xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <xsl:function name="c:primary" as="map(*)">
    <xsl:param name="t"/><xsl:param name="p" as="xs:integer"/><xsl:param name="d" as="xs:integer"/>
    <xsl:choose>
      <xsl:when test="$t[$p] = '('">
        <xsl:variable name="r" select="c:expr($t, $p + 1, c:nest($d))"/>
        <xsl:sequence select="if ($t[$r?p] = ')') then map { 'v': $r?v, 'p': $r?p + 1 } else c:fail('syntax')"/>
      </xsl:when>
      <xsl:when test="matches(string($t[$p]), '^([0-9]+\.?[0-9]*|\.[0-9]+)$')">
        <xsl:variable name="v" as="xs:double" select="xs:double(replace($t[$p], '\.$', ''))"/>
        <xsl:sequence select="if (c:finite($v)) then map { 'v': $v, 'p': $p + 1 } else c:fail('math')"/> <!-- INF: too big -->
      </xsl:when>
      <xsl:otherwise><xsl:sequence select="c:fail('syntax')"/></xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <!-- same output as C printf("%.12g"): exact decimal value of the double, rounded half to even -->
  <xsl:function name="c:format12" as="xs:string">
    <xsl:param name="v" as="xs:double"/>
    <xsl:choose>
      <xsl:when test="$v = 0">0</xsl:when>
      <xsl:otherwise>
        <xsl:variable name="x" as="xs:decimal" select="abs(xs:decimal($v))"/>
        <xsl:variable name="e0" as="xs:integer" select="xs:integer(floor(math:log10(abs($v))))"/>
        <xsl:variable name="en" select="c:fix($x, $e0)"/>
        <xsl:variable name="e" as="xs:integer" select="$en[1]"/>
        <xsl:variable name="d" select="replace(string($en[2]), '0+$', '')"/>
        <xsl:variable name="sign" select="if ($v lt 0) then '-' else ''"/>
        <xsl:variable name="zeros" select="'000000000000'"/>
        <xsl:sequence select="$sign ||
          (if ($e lt -4 or $e ge 12) then
             substring($d, 1, 1) || (if (string-length($d) gt 1) then '.' || substring($d, 2) else '')
             || 'e' || (if ($e lt 0) then '-' else '+') || format-integer(abs($e), '00')
           else if ($e lt 0) then '0.' || substring($zeros, 1, -$e - 1) || $d
           else if (string-length($d) le $e + 1) then $d || substring($zeros, 1, $e + 1 - string-length($d))
           else substring($d, 1, $e + 1) || '.' || substring($d, $e + 2))"/>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:function>

  <!-- returns (e, n) with n = round-half-even(x * 10^(11 - e)) having exactly 12 digits -->
  <xsl:function name="c:fix" as="xs:integer+">
    <xsl:param name="x" as="xs:decimal"/><xsl:param name="e" as="xs:integer"/>
    <xsl:variable name="s" as="xs:integer" select="11 - $e"/>
    <xsl:variable name="scaled" as="xs:decimal" select="
        if ($s ge 0) then $x * c:pow10($s) else $x div c:pow10(-$s)"/>
    <xsl:variable name="n" as="xs:integer" select="xs:integer(round-half-to-even($scaled))"/>
    <xsl:sequence select="
        if ($n ge 1000000000000) then c:fix($x, $e + 1)
        else if ($n lt 100000000000) then c:fix($x, $e - 1)
        else ($e, $n)"/>
  </xsl:function>

  <xsl:function name="c:pow10" as="xs:decimal">
    <xsl:param name="k" as="xs:integer"/>
    <xsl:sequence select="if ($k = 0) then 1 else 10 * c:pow10($k - 1)"/>
  </xsl:function>

</xsl:stylesheet>
