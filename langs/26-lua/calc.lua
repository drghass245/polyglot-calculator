-- Basic calculator: REPL, or batch mode with --batch / piped stdin.

local MAX_LEN = 1000  -- longer lines are a syntax error
local MAX_DEPTH = 100 -- deeper nesting of ( unary-signs ^ is a syntax error

local tokens, pos, depth

local function peek() return tokens[pos] or "" end
local function take() local t = peek(); pos = pos + 1; return t end
local function fail(msg) error({ calc = msg }, 0) end

local function nest(step)
  depth = depth + step
  if depth > MAX_DEPTH then fail("syntax") end
end

local expr

local function primary()
  local t = take()
  if t == "(" then
    nest(1)
    local v = expr()
    if take() ~= ")" then fail("syntax") end
    nest(-1)
    return v
  end
  if t:match("^[0-9]+%.?[0-9]*$") or t:match("^%.[0-9]+$") then
    local v = tonumber(t) + 0.0
    if v == math.huge then fail("math") end -- too big for a double
    return v
  end
  fail("syntax")
end

local unary

local function power() -- ^ (right-associative)
  local base = primary()
  if peek() ~= "^" then return base end
  take()
  nest(1)
  local e = unary()
  nest(-1)
  local r = base ^ e
  if r ~= r or r == math.huge or r == -math.huge then fail("math") end
  return r
end

function unary() -- - +
  if peek() == "-" or peek() == "+" then
    local sign = take()
    nest(1)
    local v = unary()
    nest(-1)
    if sign == "-" then return -v end
    return v
  end
  return power()
end

local function term() -- * / %
  local v = unary()
  while peek() == "*" or peek() == "/" or peek() == "%" do
    local op, r = take(), unary()
    if op == "*" then v = v * r
    elseif r == 0 then fail("division by zero")
    elseif op == "/" then v = v / r
    else v = math.fmod(v, r) -- sign of the dividend (Lua's % follows the divisor)
    end
  end
  return v
end

function expr() -- + -
  local v = term()
  while peek() == "+" or peek() == "-" do
    if take() == "+" then v = v + term() else v = v - term() end
  end
  return v
end

local function evaluate(text)
  if #text > MAX_LEN or text:find("[^0-9+%-*/%%^(). \t]") then return "Error: syntax" end
  tokens, pos, depth = {}, 1, 0
  local i = 1
  while i <= #text do -- tokens: number | any other non-space character
    local s, e = text:find("^[0-9]+%.?[0-9]*", i)
    if not s then s, e = text:find("^%.[0-9]+", i) end
    if not s then s, e = text:find("^[^ \t]", i) end
    if s then tokens[#tokens + 1] = text:sub(s, e); i = e + 1 else i = i + 1 end
  end
  local ok, v = pcall(function()
    local v = expr()
    if pos <= #tokens then fail("syntax") end
    if v ~= v or v == math.huge or v == -math.huge then fail("math") end
    return v
  end)
  if not ok then
    if type(v) == "table" then return "Error: " .. v.calc end
    error(v, 0)
  end
  return string.format("%.12g", v + 0.0) -- + 0.0 turns -0 into 0
end

local interactive = true
for _, a in ipairs(arg) do if a == "--batch" then interactive = false end end
if interactive then io.write("Calculator (Lua). Type an expression, q to quit.\n> "); io.flush() end
for raw in io.lines() do
  local line = raw:gsub("\r$", "") -- loop variables are read-only in Lua 5.5
  local w = line:match("^[ \t]*(.-)[ \t]*$")
  if interactive and (w == "q" or w == "quit" or w == "exit") then break end
  if w ~= "" then print(evaluate(line)) end
  if interactive then io.write("> "); io.flush() end
end
