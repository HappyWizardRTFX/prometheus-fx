--!strict
-- Small functions that several of these parts use.
local Gui = require(script.Parent.Parent.Gui)

local Helpers = {}

Helpers.segBg = Gui.tint("panel", Gui.colors.groupSegment)

Helpers.rowHover = Gui.tint("buttonFill", Gui.colors.groupHover)

Helpers.tagBg = Gui.tint("panel", Gui.colors.tag)

Helpers.eyeHint = "Solo: show only highlighted emitters in the scene."

return Helpers
