--!strict
-- Approved r5 changed state: highlight-colour caption and the field's edge
-- mark. No orange warning dot; the caption gesture resets only a changed value.
-- Defaults are what a new Roblox emitter / new PFX track starts with.
-- The number and caption have separate gesture owners. The caption calls
-- right() once; an unchanged value is inert.
local Mark = {}

local Gui = require(script.Parent.Gui)

export type Mark = { render: () -> boolean, right: () -> boolean }

function Mark.attach(
	caption: GuiButton,
	changed: () -> boolean,
	reset: () -> boolean,
	defaultText: () -> string
): Mark
	local base = caption:GetAttribute("Hint")

	return {
		right = function(): boolean
			if not changed() then
				return false
			end

			reset()
			return true
		end,

		render = function(): boolean
			local isChanged = changed()

			-- ThemeInk owns text roles/contrast; ThemeRegistry refs are surfaces.
			local color = if isChanged then Gui.colors.accent else Gui.colors.muted
			Gui.paint(caption, "TextColor3", color)
			local label = caption:FindFirstChild("CaptionText")
			if label and label:IsA("TextLabel") then
				Gui.paint(label, "TextColor3", color)
			end

			caption:SetAttribute(
				"Hint",
				if isChanged
					then "Default: " .. defaultText() .. ". Right-click to reset."
					else (if type(base) == "string" then base else "Default: " .. defaultText())
			)

			return isChanged
		end,
	}
end

return Mark
