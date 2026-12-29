--!strict
-- Small functions that several parts of the menu use.
local Gui = require(script.Parent.Parent.Gui)

local Helpers = {}

function Helpers.corner(object: GuiObject, pixels: number)
	local old = object:FindFirstChildOfClass("UICorner")
	if old then
		old.CornerRadius = UDim.new(0, pixels)
	else
		Gui.corner(object, pixels)
	end
end

function Helpers.sameSelection(a: { Instance }, b: { Instance }): boolean
	if #a ~= #b then
		return false
	end

	local members: { [Instance]: boolean } = {}

	for _, object in a do
		members[object] = true
	end

	for _, object in b do
		if not members[object] then
			return false
		end
	end

	return true
end

return Helpers
