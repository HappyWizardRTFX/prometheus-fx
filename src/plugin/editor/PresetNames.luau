--!strict
local Folding = require(script.Parent.UnicodeCaseFold)
local normalize = require(script.Parent.UnicodeNFC)

local Names = { unicodeVersion = Folding.version, maximum = 40, maximumBytes = 4096 }

local function space(code: number): boolean
	return code == 0x20
		or code == 0xA0
		or code == 0x1680
		or (code >= 0x2000 and code <= 0x200A)
		or code == 0x202F
		or code == 0x205F
		or code == 0x3000
end

function Names.key(value: string): string
	if not string.find(value, "[\128-\255]") then
		return string.lower(value)
	end

	local pieces = {}

	for _, code in utf8.codes(normalize(value)) do
		table.insert(pieces, Folding.mappings[code] or utf8.char(code))
	end

	-- Full case folding can introduce decomposed sequences.
	return normalize(table.concat(pieces))
end

function Names.trim(value: string): string
	local starts, codes = {}, {}
	for at, code in utf8.codes(value) do
		table.insert(starts, at)
		table.insert(codes, code)
	end

	local first, last = 1, #codes
	while first <= last and space(codes[first]) do
		first += 1
	end

	while last >= first and space(codes[last]) do
		last -= 1
	end

	return if first > last
		then ""
		else string.sub(value, starts[first], (starts[last + 1] or (#value + 1)) - 1)
end

function Names.validate(raw: string, allowClassic: boolean?): (string?, string?, string?)
	if #raw > Names.maximumBytes then
		return nil, nil, "Name is too large to save."
	end

	if not utf8.len(raw) then
		return nil, nil, "Name must contain valid UTF-8."
	end

	for _, code in utf8.codes(raw) do
		if code < 0x20 or (code >= 0x7F and code <= 0x9F) or code == 0x2028 or code == 0x2029 then
			return nil, nil, "Name must be a single line."
		end
	end

	local name = Names.trim(raw)
	local length = 0

	for _ in utf8.graphemes(name) do
		length += 1
	end

	if length < 1 or length > Names.maximum then
		return nil, nil, "Name must be 1-40 characters."
	end

	local key = Names.key(name)
	if not allowClassic and key == "classic" then
		return nil, nil, "Classic is a built-in preset."
	end

	return name, key, nil
end

function Names.suggest(sceneName: string, fallback: string): string
	if not utf8.len(sceneName) then
		return fallback
	end

	-- Current names start with a numbered type prefix. Keep every digit in
	-- their label. Read the two-digit suffix only for the old convention.
	local label = string.match(sceneName, "^[PAE]_%d%d+_(.+)$")
		or string.match(sceneName, "^[PAE]_(.+)_%d%d$")
		or sceneName
	label = Names.trim(label)

	local count, last = 0, 0

	for _, finish in utf8.graphemes(label) do
		count += 1
		if count > Names.maximum then
			break
		end

		last = finish
	end

	local name = Names.validate(string.sub(label, 1, last))
	return name or fallback
end

type Sortable = { name: string, id: string, key: string? }

function Names.less(a: Sortable, b: Sortable): boolean
	local ka, kb = a.key or Names.key(a.name), b.key or Names.key(b.name)
	return if ka ~= kb then ka < kb else if a.name ~= b.name then a.name < b.name else a.id < b.id
end

return Names
