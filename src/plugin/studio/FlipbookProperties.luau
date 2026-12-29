--!strict
local BatchEdit = require(script.Parent.BatchEdit)

local Flipbook = {}
local layouts = Enum.ParticleFlipbookLayout
local defaultSpeed, engineDefaultRate = 12, NumberRange.new(1)
local gridSizes = { [layouts.Grid2x2] = 2, [layouts.Grid4x4] = 4, [layouts.Grid8x8] = 8 }

local fields =
	table.freeze({ "FlipbookSizeX", "FlipbookSizeY", "FlipbookLayout", "FlipbookFramerate", "FlipbookMode" })
Flipbook.fields = fields

local managed: { [string]: boolean } = {}

for _, name in fields do
	managed[name] = true
end

Flipbook.managed = table.freeze(managed)
Flipbook.maximumAxis = 64

export type Patch = {
	layout: Enum.ParticleFlipbookLayout?,
	columns: number?,
	rows: number?,
	speed: number?,
	framerate: NumberRange?,
	mode: Enum.ParticleFlipbookMode?,
	preserveFramerate: boolean?,
}

export type State = {
	FlipbookLayout: Enum.ParticleFlipbookLayout,
	FlipbookSizeX: number,
	FlipbookSizeY: number,
	FlipbookFramerate: NumberRange,
	FlipbookMode: Enum.ParticleFlipbookMode,
}

export type Source = ParticleEmitter

function Flipbook.source(target: Instance?): Source?
	return if target and target:IsA("ParticleEmitter") then target else nil
end

function Flipbook.speed(range: NumberRange): number
	return (range.Min + range.Max) / 2
end

function Flipbook.grid(state: State): (number, number)
	if state.FlipbookLayout == layouts.Custom then
		return state.FlipbookSizeX, state.FlipbookSizeY
	end

	local size = gridSizes[state.FlipbookLayout] or 1
	return size, size
end

local function shifted(range: NumberRange, midpoint: number): NumberRange?
	if midpoint ~= midpoint or midpoint < 0 or midpoint == math.huge then
		return nil
	end

	local move = midpoint - Flipbook.speed(range)
	local low, high = range.Min + move, range.Max + move
	if not (low >= 0 and math.abs(high) < math.huge) then
		return nil
	end

	local nextRange = NumberRange.new(low, high)
	local width, nextWidth = range.Max - range.Min, nextRange.Max - nextRange.Min
	if
		math.abs(nextRange.Min) >= math.huge
		or math.abs(nextRange.Max) >= math.huge
		or (width > 0 and (nextWidth <= 0 or math.abs(nextWidth - width) > math.max(1e-6, width * 1e-5)))
	then
		return nil
	end

	return nextRange
end

local function axis(value: number): boolean
	return value >= 1 and value <= Flipbook.maximumAxis and value % 1 == 0
end

function Flipbook.read(source: ParticleEmitter?, patch: Patch?): (State, string?)
	local layout = if source then source.FlipbookLayout else layouts.None
	local columns, rows =
		if source then source.FlipbookSizeX else 1, if source then source.FlipbookSizeY else 1

	local rate = if source then source.FlipbookFramerate else NumberRange.new(defaultSpeed)
	local issue: string? = nil

	if patch then
		if
			layout == layouts.None
			and patch.layout
			and patch.layout ~= layouts.None
			and rate == engineDefaultRate
			and patch.speed == nil
			and patch.framerate == nil
			and not patch.preserveFramerate
		then
			rate = NumberRange.new(defaultSpeed)
		end

		layout = patch.layout or layout
		if layout == layouts.Custom then
			if (patch.columns and not axis(patch.columns)) or (patch.rows and not axis(patch.rows)) then
				issue = "Enter a whole number from 1 to 64."
			else
				columns, rows = patch.columns or columns, patch.rows or rows
			end
		end

		if patch.framerate then
			rate = patch.framerate
		elseif patch.speed ~= nil then
			local nextRate = shifted(rate, patch.speed)
			if nextRate then
				rate = nextRate
			else
				issue = "Enter a speed that can preserve the current framerate range."
			end
		end
	end

	return {
		FlipbookLayout = layout,
		FlipbookSizeX = columns,
		FlipbookSizeY = rows,
		FlipbookFramerate = rate,
		FlipbookMode = if patch and patch.mode
			then patch.mode
			elseif source then source.FlipbookMode
			else Enum.ParticleFlipbookMode.Loop,
	},
		issue
end

function Flipbook.sync(source: ParticleEmitter, copy: ParticleEmitter, patch: Patch?)
	local nextState: any = Flipbook.read(source, patch)
	local target: any = copy

	for _, field in fields do
		if target[field] ~= nextState[field] then
			target[field] = nextState[field]
		end
	end
end

function Flipbook.append(emitter: ParticleEmitter, patch: Patch, plan: BatchEdit.Plan): string?
	local state, issue = Flipbook.read(emitter, patch)
	if issue then
		return issue
	end

	local desired: any = state
	local target: any = emitter

	local enabled = {
		FlipbookLayout = patch.layout ~= nil,
		FlipbookSizeX = state.FlipbookLayout == layouts.Custom and patch.columns ~= nil,
		FlipbookSizeY = state.FlipbookLayout == layouts.Custom and patch.rows ~= nil,
		FlipbookFramerate = patch.framerate ~= nil
			or patch.speed ~= nil
			or (patch.layout ~= nil and not patch.preserveFramerate),
		FlipbookMode = patch.mode ~= nil,
	}

	for _, field in fields do
		local before, after = target[field], desired[field]
		if (enabled :: any)[field] and before ~= after then
			table.insert(plan.fields, {
				before = before,
				after = after,

				read = function()
					return target[field]
				end,

				write = function(value)
					target[field] = value
				end,
			})
		end
	end

	return nil
end

return Flipbook
