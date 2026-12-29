--!strict
-- Finds what is under the mouse.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Pointer = require(script.Parent.Parent.PointerGeometry)
local RingView = require(script.Parent.Parent.RingMenuView)
local Context = require(script.Parent.Context)

local Pointing = {}

-- Creates the functions that find rows and ring items.
function Pointing.create(menu: Context.Context)
	local host = menu.host
	local frame = menu.frame
	local list = menu.list

	local function atPoint(point: Vector2): string?
		if not frame.Visible then
			return nil
		end

		for kind, row in menu.rows do
			local offset = point - (PanelScale.logicalPosition(row, host))
			if
				offset.X >= 0
				and offset.Y >= 0
				and offset.X <= PanelScale.logicalSize(row).X
				and offset.Y <= PanelScale.logicalSize(row).Y
			then
				return kind
			end
		end

		return nil
	end
	menu.atPoint = atPoint

	local function presetAt(point: Vector2): Context.Row?
		if not frame.Visible then
			return nil
		end

		local top = PanelScale.logicalPosition(list, host)
		if not Pointer.contains(point - top, PanelScale.logicalSize(list)) then
			return nil
		end

		for _, row in menu.presetRows do
			local offset = point - (PanelScale.logicalPosition(row.button, host))
			if row.button.Visible and row.button.Active and menu.canCreateAt(row, offset) then
				return row
			end
		end

		return nil
	end
	menu.presetAt = presetAt

	local function ringAt(point: Vector2): (string?, number?)
		if not menu.opened or not menu.ring or not frame.Visible then
			return nil, nil
		end

		local count = if menu.ringQuarter > 0 and menu.available(menu.options[menu.ringQuarter].kind)
			then #menu.ringItems
			else 0

		return RingView.hit(
			(point - PanelScale.logicalPosition(menu.ring.root, host)) / menu.ringFit,
			menu.ringQuarter,
			count
		)
	end
	menu.ringAt = ringAt
end

return Pointing
