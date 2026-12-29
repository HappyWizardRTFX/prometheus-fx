--!strict
local Scope = require(script.Parent.Scope)
local Scale = require(script.Parent.PanelScale)

type Field = { shown: boolean, hiding: boolean, beforeHide: (() -> ())? }
type Fields = { [GuiObject]: Field }

local viewports: { [Instance]: Fields } = {}
local Clip = {}

local function apply(scroll: ScrollingFrame, control: GuiObject, field: Field)
	if field.hiding then
		return
	end

	local last = scroll.AbsoluteWindowSize.Y / Scale.scaleOf(scroll)
	local top = Scale.logicalPosition(control, scroll).Y
	local bottom = top + Scale.logicalSize(control, scroll).Y

	-- Roblox culls controls off the canvas. Keep the rounded native paint out
	-- of the header and gutter while the field straddles a viewport edge.
	local crosses = last > 0 and top < last and bottom > 0 and (top < 0 or bottom > last)
	local shown = field.shown and not crosses
	if shown ~= control.Visible then
		if crosses and not shown and field.beforeHide then
			field.hiding = true
			field.beforeHide()
			field.hiding = false
		end

		control.Visible = shown
	end
end

function Clip.new(scroll: ScrollingFrame, scope: Scope.Scope): () -> ()
	local fields: Fields = {}
	viewports[scroll] = fields
	local pending: thread? = nil
	local function refresh()
		if pending or scope.destroyed then
			return
		end

		pending = task.defer(function()
			pending = nil

			if not scroll.Visible then
				return
			end

			for control, field in fields do
				if control.Parent then
					apply(scroll, control, field)
				end
			end
		end)
	end

	for _, property in { "CanvasPosition", "AbsolutePosition", "AbsoluteWindowSize", "Visible" } do
		scope:track(scroll:GetPropertyChangedSignal(property):Connect(refresh))
	end

	scope:addCleanup(function()
		if pending then
			task.cancel(pending)
		end

		viewports[scroll] = nil
		table.clear(fields)
	end)

	return refresh
end

function Clip.track(control: GuiObject, scope: Scope.Scope, beforeHide: (() -> ())?): (boolean) -> ()
	local scroll = control:FindFirstAncestorWhichIsA("ScrollingFrame") :: ScrollingFrame?
	local fields = if scroll then viewports[scroll] else nil
	if not scroll or not fields then
		return function(shown)
			control.Visible = shown
		end
	end

	local field = { shown = control.Visible, hiding = false, beforeHide = beforeHide }
	fields[control] = field

	scope:addCleanup(function()
		fields[control] = nil
	end)

	return function(shown)
		field.shown = shown
		apply(scroll, control, field)
	end
end

return Clip
