# Basic calculator: REPL, or batch mode with --batch / piped stdin.

class CalcError < StandardError; end

MAX_LEN = 1000  # longer lines are a syntax error
MAX_DEPTH = 100 # deeper nesting of ( unary-signs ^ is a syntax error

class Parser
  def initialize(text)
    @syntax_error = text.bytesize > MAX_LEN || !text.match?(/\A[0-9+\-*\/%^(). \t]*\z/n)
    @tokens = @syntax_error ? [] : text.scan(/[0-9]+\.?[0-9]*|\.[0-9]+|[^ \t]/n)
    @pos = 0
    @depth = 0
  end

  def nest(step)
    @depth += step
    raise CalcError, 'syntax' if @depth > MAX_DEPTH
  end

  def peek = @tokens[@pos] || ''

  def take
    t = peek
    @pos += 1
    t
  end

  def run
    raise CalcError, 'syntax' if @syntax_error
    v = expr
    raise CalcError, 'syntax' if @pos < @tokens.size
    v
  end

  def expr # + -
    v = term
    v = take == '+' ? v + term : v - term while %w[+ -].include?(peek)
    v
  end

  def term # * / %
    v = unary
    while %w[* / %].include?(peek)
      op = take
      r = unary
      if op == '*' then v *= r
      elsif r.zero? then raise CalcError, 'division by zero'
      elsif op == '/' then v /= r
      else v = fmod(v, r)
      end
    end
    v
  end

  # Exact remainder with the sign of the dividend, like C fmod (Float#remainder computes
  # x - y*trunc(x/y) and loses precision): subtract |y|*2^k for k = n..0; every step is exact.
  def fmod(x, y)
    a = x.abs
    b = y.abs
    return Float::NAN unless a.finite?
    return x if a < b
    k = 0
    k += 1 while b * 2.0**(k + 1) <= a
    k.downto(0) { |i| a -= b * 2.0**i if a >= b * 2.0**i }
    x.negative? ? -a : a
  end

  def unary # - +
    if %w[- +].include?(peek)
      sign = take
      nest(1)
      v = unary
      nest(-1)
      return sign == '-' ? -v : v
    end
    power
  end

  def power # ^ (right-associative)
    base = primary
    return base unless peek == '^'
    take
    nest(1)
    e = unary
    nest(-1)
    raise CalcError, 'math' if base.negative? && e != e.round # would be a complex number
    r = base**e
    raise CalcError, 'math' unless r.is_a?(Float) && r.finite?
    r
  end

  def primary
    t = take
    if t == '('
      nest(1)
      v = expr
      raise CalcError, 'syntax' unless take == ')'
      nest(-1)
      return v
    end
    if t.match?(/\A([0-9]+\.?[0-9]*|\.[0-9]+)\z/)
      v = t.to_f
      raise CalcError, 'math' if v.infinite? # too big for a double
      return v
    end
    raise CalcError, 'syntax'
  end
end

# Same output as C printf("%.12g"). Done by hand because Ruby's %g rounds twice
# (5304768.8019349999 -> "5304768.80194") and can keep trailing zeros:
# take 26 exact digits from %e and round to 12, ties to even.
def format12(v)
  return '0' if v.zero?
  mant, e = format('%.25e', v.abs).split('e')
  digits = mant.delete('.')
  exp = e.to_i
  head = digits[0, 12].to_i
  rest = digits[12..]
  half = '5' + '0' * (rest.size - 1)
  head += 1 if rest > half || (rest == half && head.odd?)
  if head >= 10**12
    head /= 10
    exp += 1
  end
  d = head.to_s.sub(/0+\z/, '')
  sign = v.negative? ? '-' : ''
  if exp < -4 || exp >= 12
    m = d.size > 1 ? "#{d[0]}.#{d[1..]}" : d
    return format('%s%se%s%02d', sign, m, exp.negative? ? '-' : '+', exp.abs)
  end
  return "#{sign}0.#{'0' * (-exp - 1)}#{d}" if exp.negative?
  return "#{sign}#{d}#{'0' * (exp + 1 - d.size)}" if d.size <= exp + 1
  "#{sign}#{d[0, exp + 1]}.#{d[exp + 1..]}"
end

def evaluate(text)
  v = Parser.new(text).run
  raise CalcError, 'math' unless v.finite?
  format12(v)
rescue CalcError => e
  "Error: #{e.message}"
end

$stdout.sync = true
interactive = $stdin.tty? && !ARGV.include?('--batch')
print "Calculator (Ruby). Type an expression, q to quit.\n> " if interactive
$stdin.binmode # read bytes
$stdin.each_line do |line|
  line = line.delete_suffix("\n").delete_suffix("\r")  # chomp("\n") would also eat "\r\n"
  break if interactive && %w[q quit exit].include?(line.strip)
  puts evaluate(line) unless line.delete(" \t").empty?
  print '> ' if interactive
end
