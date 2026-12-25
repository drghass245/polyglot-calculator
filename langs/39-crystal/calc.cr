# Basic calculator: REPL, or batch mode with --batch / piped stdin.

class CalcError < Exception
end

MAX_LEN   = 1000 # longer lines are a syntax error
MAX_DEPTH =  100 # deeper nesting of ( unary-signs ^ is a syntax error

class Parser
  @tokens : Array(String)
  @pos = 0
  @depth = 0

  def initialize(text : String)
    @tokens = text.scan(/[0-9]+\.?[0-9]*|\.[0-9]+|\S/).map(&.[0])
  end

  def nest(step : Int32)
    @depth += step
    raise CalcError.new("syntax") if @depth > MAX_DEPTH
  end

  def peek : String
    @pos < @tokens.size ? @tokens[@pos] : ""
  end

  def take : String
    t = peek
    @pos += 1
    t
  end

  def run : Float64
    v = expr
    raise CalcError.new("syntax") if @pos < @tokens.size
    v
  end

  def expr : Float64 # + -
    v = term
    while peek == "+" || peek == "-"
      v = take == "+" ? v + term : v - term
    end
    v
  end

  def term : Float64 # * / %
    v = unary
    while {"*", "/", "%"}.includes?(peek)
      op = take
      r = unary
      v = if op == "*"
            v * r
          elsif r == 0
            raise CalcError.new("division by zero")
          elsif op == "/"
            v / r
          else
            fmod(v, r)
          end
    end
    v
  end

  # exact remainder with the sign of the dividend, like C fmod (Float64#remainder is not exact):
  # subtract |y|*2^k for k = n..0; every subtraction is exact
  def fmod(x : Float64, y : Float64) : Float64
    a = x.abs
    b = y.abs
    return Float64::NAN unless a.finite?
    return x if a < b
    k = 0
    while b * 2.0 ** (k + 1) <= a
      k += 1
    end
    k.downto(0) { |i| a -= b * 2.0 ** i if a >= b * 2.0 ** i }
    x < 0 ? -a : a
  end

  def unary : Float64 # - +
    if peek == "-" || peek == "+"
      sign = take
      nest(1)
      v = unary
      nest(-1)
      return sign == "-" ? -v : v
    end
    power
  end

  def power : Float64 # ^ (right-associative)
    base = primary
    return base unless peek == "^"
    take
    nest(1)
    exp = unary
    nest(-1)
    r = base ** exp
    raise CalcError.new("math") unless r.finite?
    r
  end

  def primary : Float64
    t = take
    if t == "("
      nest(1)
      v = expr
      raise CalcError.new("syntax") unless take == ")"
      nest(-1)
      return v
    end
    if t.matches?(/^([0-9]+\.?[0-9]*|\.[0-9]+)$/)
      v = t.to_f64? # nil: out of range, either too big or too small for a double
      if v.nil?
        raise CalcError.new("math") unless t.split('.')[0].lstrip('0').empty?
        return 0.0
      end
      raise CalcError.new("math") if v.infinite?
      return v
    end
    raise CalcError.new("syntax")
  end
end

def evaluate(text : String) : String
  bytes = text.to_slice # the line may hold invalid UTF-8, so look at bytes only
  return "Error: syntax" if bytes.size > MAX_LEN || bytes.any? { |b| !("0123456789+-*/%^(). \t".includes?(b.chr) && b < 128) }
  v = Parser.new(text).run
  raise CalcError.new("math") unless v.finite?
  sprintf("%.12g", v + 0.0) # + 0.0 turns -0 into 0
rescue e : CalcError
  "Error: #{e.message}"
end

interactive = STDIN.tty? && !ARGV.includes?("--batch")
print "Calculator (Crystal). Type an expression, q to quit.\n> " if interactive
while line = STDIN.gets(chomp: false)
  line = line.byte_slice(0, line.bytesize - 1) if line.ends_with?('\n')
  line = line.byte_slice(0, line.bytesize - 1) if line.ends_with?('\r')
  blank = line.to_slice.all? { |b| b == 32 || b == 9 }
  break if interactive && {"q", "quit", "exit"}.includes?(line.strip)
  puts evaluate(line) unless blank
  print "> " if interactive
  STDOUT.flush
end
