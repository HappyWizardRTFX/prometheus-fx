--!strict
local Names = {}

local Help = require(script.Parent.UIHelpData)

Names.actions = {
	"OpenQuickMenu",
	"FitAll",
	"FitSelection",
	"Auto",
	"Break",
	"Linear",
	"Constant",
	"Weighted",
	"Normalize",
	"SoloGlobal",
	"RestoreEmitters",
	"EmitSelection",
	"TogglePaths",
}

Names.labels = {
	OpenQuickMenu = "Open Quick Favorites",
	FitAll = "Fit all",
	FitSelection = "Fit selection",
	Auto = "Smooth",
	Break = "Broken",
	Linear = "Linear",
	Constant = "Step",
	Weighted = "Tangents",
	Normalize = "Fit values between 0 and 1 (normalize)",
	SoloGlobal = "Solo all emitters",
	RestoreEmitters = "Restore emitters",
	EmitSelection = "Emit selection",
	TogglePaths = "Show or hide particle paths",
}

for id, record in Help.Keys do
	Names.labels[id] = record.title
end

local digits: { [string]: string } = {
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
	Zero = "0",
}

function Names.display(chord: string): string
	if chord == "" then
		return "Unbound"
	end

	local parts = string.split(chord, "+")
	for i, part in parts do
		parts[i] = if part == "LeftShift"
			then "Shift"
			else if part == "Control"
				then "Ctrl"
				else if part == "Slash" then "/" else digits[part] or part
	end

	return table.concat(parts, "+")
end

function Names.validChord(value: string): boolean
	if value == "" then
		return true
	end

	if #value > 64 then
		return false
	end

	local parts, previous = value:split("+"), 0
	local order = { Control = 1, Alt = 2, LeftShift = 3 }

	for i = 1, #parts - 1 do
		local rank = order[parts[i]]
		if not rank or rank <= previous then
			return false
		end

		previous = rank
	end

	local key = parts[#parts]
	if
		key == "Unknown"
		or key == "Escape"
		or key == "Delete"
		or key == "Backspace"
		or key:find("Shift", 1, true)
		or key:find("Control", 1, true)
		or key:find("Alt", 1, true)
	then
		return false
	end

	local ok, item = pcall(function()
		return (Enum.KeyCode :: any)[key]
	end)

	return ok and typeof(item) == "EnumItem" and item.Value < 1000
end

-- Studio removes punctuation from settings keys. Encode the semantic ID and
-- option separately so "A.B" and "AB", or a choice and its option, stay distinct.
local function hex(text: string): string
	return (text:gsub(".", function(byte)
		return string.format("%02X", string.byte(byte))
	end))
end

local function unhex(text: string): string
	return (text:gsub("..", function(pair)
		return string.char(tonumber(pair, 16) :: number)
	end))
end

function Names.commandKey(id: string, value: string?): string
	return "PFXCmd" .. hex(id) .. (if value then "V" .. hex(value) else "")
end

function Names.commandParts(key: string): (string?, string?)
	if type(key) ~= "string" then
		return nil, nil
	end

	local id, tail = key:match("^PFXCmd([0-9A-F]+)(.*)$")
	if not id or not tail or #id % 2 ~= 0 then
		return nil, nil
	end

	if tail == "" then
		return unhex(id), nil
	end

	local option = tail:match("^V([0-9A-F]*)$")
	if not option or #option % 2 ~= 0 then
		return nil, nil
	end

	return unhex(id), unhex(option)
end

function Names.list(_bindings: { [string]: string }): { string }
	return Names.actions
end

local function actionTitle(name: string): string
	local id, value = Names.commandParts(name)
	return Names.labels[name] or (if value then tostring(id) .. " · " .. value else id or name)
end

function Names.conflict(bindings: { [string]: string }, name: string, chord: string): string?
	if chord == "" then
		return nil
	end

	for _, other in Names.list(bindings) do
		if other ~= name and bindings[other] == chord then
			return other
		end
	end

	return nil
end

function Names.validate(bindings: { [string]: string }): (boolean, string?)
	for _, name in Names.list(bindings) do
		local chord = bindings[name]
		if type(chord) ~= "string" or not Names.validChord(chord) then
			return false, "Choose a supported local shortcut."
		end

		local other = Names.conflict(bindings, name, chord)
		if other then
			return false,
				Names.display(chord)
					.. " is already used by “"
					.. actionTitle(other)
					.. "” in the same place."
		end
	end

	return true, nil
end

function Names.plan(
	bindings: { [string]: string },
	name: string,
	chord: string,
	resolution: string?
): ({ [string]: string }?, string?)
	if not table.find(Names.actions, name) or not Names.validChord(chord) then
		return nil, "Choose a supported local shortcut."
	end

	local result = table.clone(bindings)
	local other = Names.conflict(bindings, name, chord)
	if other then
		if resolution == "Swap" then
			result[other] = bindings[name] or ""
		elseif resolution == "TurnOff" then
			result[other] = ""
		else
			return nil,
				Names.display(chord)
					.. " is already used by “"
					.. actionTitle(other)
					.. "” in the same place."
		end
	end

	result[name] = chord
	local valid, problem = Names.validate(result)
	return if valid then result else nil, problem
end

function Names.conflictCount(bindings: { [string]: string }): number
	local count = 0

	for _, name in Names.list(bindings) do
		if Names.conflict(bindings, name, bindings[name]) then
			count += 1
		end
	end

	return count
end

return Names
