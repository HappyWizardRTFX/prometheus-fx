--!strict
-- Small functions that several of these parts use.
local TextService = game:GetService("TextService")

local Helpers = {}

Helpers.rowHeight, Helpers.headerHeight = 30, 32

function Helpers.textWidth(value, size)
	return TextService:GetTextSize(value, size, Enum.Font.GothamMedium, Vector2.new(4096, 30)).X
end

return Helpers
