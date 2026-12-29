--!strict
-- What several modules of this folder use.
local Gui = require(script.Parent.Parent.Gui)
local Palette = require(script.Parent.Parent.StudioPalette)
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Contract = require(script.Parent.Contract)

local Helpers = {}

Helpers.canvasRight, Helpers.canvasTop = 12, 24

Helpers.plotInset, Helpers.axisGap = 8, 4

function Helpers.contactTime(self: Contract.Graph, time: number): number
	if self.dragId and self.session and self.input.active then
		for _, key in self.session:view().source.channels.value.keys do
			if key.id == self.dragId then
				return key.t
			end
		end
	end

	return time
end

function Helpers.modifier(self: Contract.Graph): boolean
	local m = self.input.modifiers
	return MouseGestures.held("toggleKey", self.mouseSettings, m)
		or MouseGestures.held("multiKey", self.mouseSettings, m)
end

function Helpers.promotePendingBounds(self: Contract.Graph)
	local s = self.session
	local staged = self.pendingBounds
	if staged and (not s or not s.constraintWork) then
		self.pendingBounds = nil

		if s and staged.owner == s and staged.epoch == s.epoch and not s.closed and not s.deleted then
			self.bounds = staged.bounds
			self.gridDirty = true
		end
	end
end

function Helpers.paintBadges(self: Contract.Graph)
	for i, badge in self.badges do
		local base = if i == 1 then self.renderer:pulseColor(self.style) else self.style.curve
		local background =
			Tint.composite(badge.BackgroundColor3, self.style.canvas, badge.BackgroundTransparency)
		Gui.paint(badge, "TextColor3", Palette.contrastColors(base, { background }, 4.5, 0))
	end
end

return Helpers
