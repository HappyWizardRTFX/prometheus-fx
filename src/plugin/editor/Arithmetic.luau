--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)

-- Bounded arithmetic grammar, never Luau evaluation.
local Arithmetic = {}
function Arithmetic.relative(text: string): boolean
	return string.match(text, "^%s*%-%-") ~= nil or string.match(text, "^%s*[+%*/%%%^]") ~= nil
end

function Arithmetic.usesCurrent(text: string): boolean
	for token in text:gmatch("[%a_]+") do
		if token == "x" then
			return true
		end
	end

	return false
end

function Arithmetic.evaluate(input: string, current: number?): (number?, string?)
	if #input > 256 then
		return nil, "Expression is too long."
	end

	local text = input:match("^%s*(.-)%s*$") or ""
	if text:sub(1, 1) == "=" then
		text = text:sub(2)
	elseif current ~= nil and Arithmetic.relative(text) then
		text = if text:sub(1, 2) == "--" then "x-(" .. text:sub(3) .. ")" else "x" .. text
	end

	local at, depth, tokens = 1, 0, 0
	local inArguments = false
	local expression: () -> number
	local unary: () -> number

	local function skip()
		while at <= #text and text:sub(at, at):match("%s") do
			at += 1
		end
	end

	local function finite(n: number): number
		assert(n == n and math.abs(n) < math.huge, "Result must be finite.")
		return n
	end

	local functions: { [string]: ({ number }) -> number } = {
		abs = function(a)
			assert(#a == 1, "abs needs one argument.")
			return math.abs(a[1])
		end,

		sqrt = function(a)
			assert(#a == 1 and a[1] >= 0, "sqrt needs one nonnegative argument.")
			return math.sqrt(a[1])
		end,

		floor = function(a)
			assert(#a == 1, "floor needs one argument.")
			return math.floor(a[1])
		end,

		ceil = function(a)
			assert(#a == 1, "ceil needs one argument.")
			return math.ceil(a[1])
		end,

		round = function(a)
			assert(#a == 1, "round needs one argument.")
			return math.round(a[1])
		end,

		min = function(a)
			assert(#a >= 1, "min needs arguments.")
			return math.min(table.unpack(a))
		end,

		max = function(a)
			assert(#a >= 1, "max needs arguments.")
			return math.max(table.unpack(a))
		end,

		clamp = function(a)
			assert(#a == 3 and a[2] <= a[3], "clamp needs value, minimum, maximum.")
			return math.clamp(a[1], a[2], a[3])
		end,

		pow = function(a)
			assert(#a == 2, "pow needs two arguments.")
			return a[1] ^ a[2]
		end,
	}

	local function primary(): number
		tokens += 1
		depth += 1
		assert(tokens <= 128 and depth <= 24, "Expression is too complex.")
		skip()

		local char = text:sub(at, at)
		local result: number

		if char == "(" then
			at += 1
			local prior = inArguments
			inArguments = false
			result = expression()
			inArguments = prior
			skip()

			assert(text:sub(at, at) == ")", "Missing closing parenthesis.")
			at += 1
		elseif char:match("[%a_]") then
			local name = text:sub(at):match("^[%a_]+") or ""
			at += #name
			skip()

			if name == "x" then
				result = assert(current, "x needs a current value.")
			elseif name == "pi" then
				result = math.pi
			elseif name == "e" then
				result = math.exp(1)
			else
				local fn = assert(functions[name], "Unknown arithmetic function.")
				assert(text:sub(at, at) == "(", "Function arguments need parentheses.")
				at += 1

				local args = {}
				local prior = inArguments
				inArguments = true

				repeat
					table.insert(args, expression())
					skip()

					if text:sub(at, at) ~= "," then
						break
					end

					at += 1
				until #args >= 16

				inArguments = prior
				assert(text:sub(at, at) == ")", "Missing closing parenthesis.")
				at += 1
				result = fn(args)
			end
		else
			local start = at
			local allowComma = not inArguments

			while at <= #text do
				local c, prev = text:sub(at, at), text:sub(at - 1, at - 1)
				if c == "," and allowComma and text:sub(at + 1, at + 1):match("%d") then
					allowComma = false
					at += 1
				elseif c:match("[%d%.eE]") or ((c == "+" or c == "-") and prev:match("[eE]")) then
					if c:match("[%.eE]") then
						allowComma = false
					end

					at += 1
				else
					break
				end
			end

			local number = text:sub(start, at - 1):gsub(",", ".")
			result = assert(tonumber(number), "Enter a number or arithmetic expression.")
		end

		depth -= 1
		return finite(result)
	end

	local function power(): number
		local result = primary()
		skip()
		local two = text:sub(at, at + 1) == "**"
		if two or text:sub(at, at) == "^" then
			at += if two then 2 else 1
			result = finite(result ^ unary())
		end

		return result
	end

	unary = function(): number
		skip()
		local c = text:sub(at, at)
		if c == "+" or c == "-" then
			at += 1
			tokens += 1
			assert(tokens <= 128, "Expression is too complex.")

			return (if c == "-" then -1 else 1) * unary()
		end

		return power()
	end

	local function product(): number
		local result = unary()

		while true do
			skip()
			local c = text:sub(at, at)
			if c ~= "*" and c ~= "/" and c ~= "%" then
				break
			end

			at += 1
			local right = unary()
			assert((c ~= "/" and c ~= "%") or right ~= 0, "Cannot divide by zero.")

			result = finite(
				if c == "*" then result * right else if c == "/" then result / right else result % right
			)
		end

		return result
	end

	expression = function(): number
		local result = product()

		while true do
			skip()
			local c = text:sub(at, at)
			if c ~= "+" and c ~= "-" then
				break
			end

			at += 1
			local right = product()
			result = finite(result + (if c == "+" then right else -right))
		end

		return result
	end

	local ok, value = pcall(function()
		local result = expression()
		skip()
		assert(at > #text, "Unexpected expression text.")

		return finite(result)
	end)
	local message = if ok then nil else ErrorText.clean(value)

	return if ok then value else nil, message
end

-- Gesture steps have an authored decimal grid. Remove arithmetic noise only
-- when both operands already lie on that grid; arbitrary typed precision stays exact.
function Arithmetic.cleanStep(n: number, base: number, amount: number): number
	for digits = 0, 12 do
		local scale = 10 ^ digits
		local function onGrid(v: number): boolean
			local nearest = math.round(v * scale) / scale
			return math.abs(v - nearest) <= math.abs(v) * 8.881784197001252e-16
		end

		if onGrid(base) and onGrid(amount) then
			return tonumber(string.format("%." .. digits .. "f", n)) or n
		end
	end

	return n
end

return Arithmetic
