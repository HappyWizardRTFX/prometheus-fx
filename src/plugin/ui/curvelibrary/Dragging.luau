--!strict
-- Drags a curve to another place.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local Context = require(script.Parent.Context)

local Dragging = {}

-- Creates the functions that move a curve.
function Dragging.create(library: Context.Context)
	local view = library.view
	local input = library.input
	local list = library.list
	local ghost = library.ghost
	local marker = library.marker
	local current = library.current
	local openMenu = library.openMenu

	local function slot(point: Vector2): number
		local columns = math.max(1, list:GetAttribute("Columns") :: number? or 1)
		local pitch = list:GetAttribute("Pitch") :: number? or 28

		return math.clamp(
			math.floor((point.Y + PanelScale.canvasPosition(list).Y) / pitch) * columns
				+ math.floor((point.X + pitch / 2) / pitch)
				+ 1,
			1,
			#library.model.order + 1
		)
	end

	local function move(point: Vector2, delta: Vector2, dt: number)
		local state = library.drag
		if not state then
			return
		end

		if state.generation ~= library.generation or not current(state.context) then
			input:finish(true)
			return
		end

		state.moved = state.moved or delta.Magnitude > 4
		if not state.moved or not state.id then
			return
		end

		if #ghost:GetChildren() == 0 then
			local copy = state.button:Clone()
			copy.Position, copy.Size, copy.ZIndex = UDim2.new(), UDim2.fromScale(1, 1), 63
			copy.Active, copy.Interactable = false, false
			for _, child in copy:GetDescendants() do
				if child:IsA("GuiObject") then
					child.ZIndex = 64
				end
			end

			copy.Parent = ghost
		end

		ghost.Visible = true
		local p = input:position(library.overlays)
		ghost.Position = UDim2.fromOffset(p.X + 8, p.Y + 8)

		local inside = point.X >= 0
			and point.Y >= 0
			and point.X <= PanelScale.logicalSize(list).X
			and point.Y <= PanelScale.logicalSize(list).Y
		marker.Visible = inside

		if not inside then
			return
		end

		local direction = if point.Y < 12
			then -1
			else if point.Y > PanelScale.logicalSize(list).Y - 12 then 1 else 0

		PanelScale.setCanvasPosition(
			list,
			Vector2.new(
				0,
				math.clamp(
					PanelScale.canvasPosition(list).Y + direction * 140 * dt,
					0,
					math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
				)
			)
		)

		state.slot = slot(point)
		local columns = math.max(1, list:GetAttribute("Columns") :: number? or 1)
		local pitch = list:GetAttribute("Pitch") :: number? or 28
		marker.Position = UDim2.fromOffset(
			((state.slot - 1) % columns) * pitch,
			math.floor((state.slot - 1) / columns) * pitch + (pitch - 24) / 2
		)
	end
	library.move = move

	local function blankHeader(): boolean
		if
			not view.root.Visible
			or view.root:GetAttribute("ColorGradient") == true
			or not view.tools[1].Visible
			or not input:inside(view.toolbar)
		then
			return false
		end

		if list.Visible and input:inside(list) then
			for _, button in view.templates do
				if button.Visible and input:inside(button) then
					return false
				end
			end
		end

		for _, button in view.tools do
			if button.Visible and input:inside(button) then
				return false
			end
		end

		local more = view.overflow.presetsMore
		return not input:inside(view.settings) and not (more.Visible and input:inside(more))
	end
	library.blankHeader = blankHeader

	local function finish(cancel: boolean)
		local state = library.drag
		library.drag = nil
		library.clearGhost()

		if not state or cancel or state.generation ~= library.generation or not current(state.context) then
			return
		end

		local point = input:position(list)
		local moved = state.moved or (point - state.start).Magnitude > 4
		if not moved and state.canClick then
			if state.id and input:inside(state.button) then
				openMenu("Remove", state.id)
			elseif not state.id and blankHeader() then
				openMenu("Restore")
			end

			return
		end

		if not state.canSort or not moved or not state.id or not input:inside(list) then
			return
		end

		local from = table.find(library.model.order, state.id)
		if not from then
			return
		end

		local nextModel, destination = Library.copy(library.model), slot(point)
		table.remove(nextModel.order, from)

		if destination > from then
			destination -= 1
		end

		table.insert(nextModel.order, math.clamp(destination, 1, #nextModel.order + 1), state.id)
		library.change(nextModel, "Curve moved", state.context)
	end
	library.finish = finish
end

return Dragging
