--!strict
-- Small functions that several of these parts use.
local TextService = game:GetService("TextService")

local Helpers = {}

function Helpers.textWidth(text: string, size: number, font: Enum.Font): number
	return math.ceil(TextService:GetTextSize(text, size, font, Vector2.new(4096, 40)).X)
end

return Helpers
