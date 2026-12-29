--!strict
local Session = require(script.Parent.EditorSession)
local Capability = require(script.Parent.TangentCapability)

local Shape = {}
Shape.names = { "Auto", "Break", "Linear", "Constant", "Weighted" }
Shape.labels = {
	Auto = "Smooth",
	Linear = "Linear",
	Constant = "Step",
	Break = "Broken",
	Weighted = "Tangents",
} :: { [string]: string }

export type State = {
	total: number,
	cubic: number,
	counts: { [string]: number },
	editable: boolean,
	tangents: boolean,
	reason: string?,
}

function Shape.read(s: Session.Session?): State
	local result: State =
		{ total = 0, cubic = 0, counts = {}, editable = s ~= nil and s:isEditable(), tangents = false }

	local curve = if s then s:view().source.channels.value else nil
	if not s or not curve then
		return result
	end

	result.tangents, result.reason = Capability.check(curve, s.selection)

	for i, key in curve.keys do
		if not s.selection[key.id] then
			continue
		end

		result.total += 1
		local incoming = curve.keys[i - 1]
		local same = not incoming or incoming.interpolation == key.interpolation

		local mode = if key.interpolation == "Cubic"
			then (if key.tangent == "Broken" then "Break" else "Auto")
			else key.interpolation

		if same then
			result.counts[mode] = (result.counts[mode] or 0) + 1
		end

		if same and key.interpolation == "Cubic" then
			result.cubic += 1

			if key.weighted then
				result.counts.Weighted = (result.counts.Weighted or 0) + 1
			end
		end
	end

	return result
end

function Shape.enabled(state: State, name: string): boolean
	return state.editable and state.total > 0 and (name ~= "Weighted" or state.tangents)
end

function Shape.selection(state: State, name: string): string
	local count = state.counts[name] or 0
	return if state.total > 0 and count == state.total then "All" else if count > 0 then "Mixed" else "None"
end

return Shape
