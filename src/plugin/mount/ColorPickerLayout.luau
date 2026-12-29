--!strict
-- Remembers where the color picker stood and how large it was.
local Preferences = require(script.Parent.Parent.editor.Preferences)

local ColorPickerLayout = {}

function ColorPickerLayout.new(preferences: Preferences.Settings, save: (string) -> boolean)
	return {
		read = function()
			return Vector2.new(preferences.colorPickerWidth, preferences.colorPickerHeight),
				Vector2.new(preferences.colorPickerX, preferences.colorPickerY)
		end,

		write = function(size: Vector2, position: Vector2)
			preferences.colorPickerWidth, preferences.colorPickerHeight = size.X, size.Y
			preferences.colorPickerX, preferences.colorPickerY = position.X, position.Y
			save("Color picker layout")
		end,
	}
end

return ColorPickerLayout
