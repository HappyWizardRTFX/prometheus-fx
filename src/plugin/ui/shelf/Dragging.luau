--!strict
-- Dragging a gradient to another place, tab or the trash.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Input = require(script.Parent.Parent.InputAdapter)
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local Draft = require(script.Parent.Parent.TextDraft)
local Context = require(script.Parent.Context)

local Dragging = {}

-- Shows where the gradient will land.
function Dragging.create(shelf: Context.Context)
	local message = shelf.message

	local function reorder(from: string, onto: string): boolean
		if from == onto then
			return false
		end

		local ids = {}

		for _, item in shelf.catalog() do
			table.insert(ids, item.id)
		end

		local a, b = table.find(ids, from), table.find(ids, onto)
		if not a or not b then
			return false
		end

		table.remove(ids, a)
		table.insert(ids, b, from)
		local after = Read.copy(shelf.layoutPrefs)
		for i = #after.order, 1, -1 do
			if table.find(ids, after.order[i]) then
				table.remove(after.order, i)
			end
		end

		for _, id in ids do
			table.insert(after.order, id)
		end

		return shelf.saveLayout(after)
	end
	shelf.reorder = reorder

	shelf.drag = nil
	shelf.ghostPreview = nil
	local dropTab: TextButton? = nil
	local dropCue = false

	local function tabAtPointer(): TextButton?
		for _, button in shelf.categories do
			if shelf.input:inside(button) then
				return button
			end
		end

		return nil
	end
	shelf.tabAtPointer = tabAtPointer

	local function markDrop(button: TextButton?)
		if dropTab == button then
			return
		end

		if dropTab then
			local stroke = dropTab:FindFirstChild("DropTarget") :: UIStroke?
			if stroke then
				stroke.Enabled = false
			end
		end

		dropTab = button

		if button then
			local stroke = button:FindFirstChild("DropTarget") :: UIStroke?
			if stroke then
				stroke.Enabled = true
			end

			message.Text = if button == shelf.trashButton
				then "Drop to delete gradient"
				else "Drop to move to " .. button.Text

			dropCue = true
		elseif dropCue then
			message.Text = ""
			dropCue = false
		end
	end
	shelf.markDrop = markDrop

	local function clearGhost()
		markDrop(nil)
		shelf.ghost.Visible = false

		if shelf.ghostPreview then
			shelf.ghostPreview:Destroy()
			shelf.ghostPreview = nil
		end
	end
	shelf.clearGhost = clearGhost
end

-- Starts and finishes a drag.
function Dragging.connect(shelf: Context.Context)
	local parent = shelf.parent
	local scope = shelf.scope
	local input = shelf.input
	local getSession = shelf.getSession
	local trashButton = shelf.trashButton
	local tileIds = shelf.tileIds
	local showHidden = shelf.showHidden
	local ghost = shelf.ghost
	local visibility = shelf.visibility
	local toggleHidden = shelf.toggleHidden
	local tabAtPointer = shelf.tabAtPointer
	local clearGhost = shelf.clearGhost

	local function dragFinish(cancel: boolean)
		local current = shelf.drag
		shelf.drag = nil
		clearGhost()

		if not current or cancel or current.generation ~= shelf.generation or not shelf.alive() then
			return
		end

		local s = getSession()
		if
			not s
			or Draft.owner(s) ~= current.owner
			or s.epoch ~= current.epoch
			or s.revision ~= current.revision
		then
			return
		end

		local point = input:position(parent)
		local moved = current.moved or (point - current.start).Magnitude > 4
		if current.sortOnly and not moved then
			return
		end

		if current.middle then
			if not moved and current.button.Parent and input:inside(current.button) then
				local hidden = table.find(shelf.layoutPrefs.hidden, current.id) ~= nil
				visibility(current.id, not hidden)
			end

			return
		end

		if moved and not current.reorder then
			return
		end

		if not moved then
			if current.button.Parent and input:inside(current.button) then
				for _, item in shelf.catalog() do
					if item.id == current.id then
						local applied =
							shelf.apply(if current.right then Builtins.reversed(item.points) else item.points)
						if applied then
							shelf.selectedId = if item.record then item.record.id else nil
							shelf.lastSource = nil
							shelf.updateSelection()
						end

						return
					end
				end
			end

			return
		end

		if input:inside(trashButton) then
			shelf.removeGradient(current.id, current.layout, current.record)
			return
		end

		local tab = tabAtPointer()
		if tab then
			shelf.moveToTab(current.id, tab:GetAttribute("TabKey") :: string, current.layout)
			return
		end

		if not input:inside(shelf.list) then
			return
		end

		for button, id in tileIds do
			local p = PanelScale.logicalPosition(button, parent)
			if
				point.X >= p.X
				and point.Y >= p.Y
				and point.X <= p.X + PanelScale.logicalSize(button).X
				and point.Y <= p.Y + PanelScale.logicalSize(button).Y
			then
				shelf.reorder(current.id, id)
				return
			end
		end
	end

	shelf.cancelDrag = function()
		if shelf.drag then
			input:finish(true)
		end

		shelf.drag = nil
		clearGhost()
	end

	local function dragPress(button: TextButton, event: InputObject)
		local middle = input:matches("shelfMiddle", event, nil, button)
		local right = input:matches("shelfOptions", event, nil, button)
		local sort = input:matches("sortPresets", event, "drag", button)

		local plainLeft = not middle
			and not right
			and Input.isButton(event, "Left")
			and not input:modified(event)

		if
			(not sort and not middle and not right and not Input.isButton(event, "Left"))
			or shelf.busy
			or input:isBlocked(event, button)
			or (input.active and input.state ~= "Wheel")
		then
			return
		end

		if input.state == "Wheel" then
			input:finish(false)
		end

		if not shelf.settleName() or not shelf.settle() or not input:claimPress(event) then
			return
		end

		local s = getSession()
		if not s or not button.Parent or not tileIds[button] then
			return
		end

		if middle and not sort then
			-- Middle click hides or shows on press, without waiting for release.
			local id = tileIds[button]
			visibility(id, table.find(shelf.layoutPrefs.hidden, id) == nil)
			return
		end

		local start = input:position(parent)

		input:begin(event, parent, function(point, delta)
			local current = shelf.drag
			if
				not current
				or current.generation ~= shelf.generation
				or s ~= getSession()
				or s.epoch ~= current.epoch
				or s.revision ~= current.revision
			then
				input:finish(true)
				return
			end

			current.moved = current.moved or delta.Magnitude > 4
			local tab = if current.moved and current.reorder then tabAtPointer() else nil
			shelf.markDrop(
				if current.moved
						and current.reorder
						and input:inside(trashButton)
					then trashButton
					else if tab and tab:GetAttribute("TabKey") ~= shelf.category then tab else nil
			)

			if current.moved and current.reorder and not shelf.ghostPreview then
				local feedback = require(script.Parent.Parent.ButtonFeedback).get(button)

				if feedback then
					feedback.state(false, false)
				end

				local preview = button:FindFirstChild("Preview")
				if preview and preview:IsA("GuiObject") then
					local copy = preview:Clone()
					shelf.ghostPreview = copy

					ghost.Size =
						UDim2.fromOffset(PanelScale.logicalSize(preview).X, PanelScale.logicalSize(preview).Y)
					ghost.BackgroundTransparency = 1
					copy.Position, copy.Size, copy.ZIndex = UDim2.new(), UDim2.fromScale(1, 1), 39
					for _, child in copy:GetDescendants() do
						if child:IsA("GuiObject") then
							child.ZIndex = 39
						end
					end

					copy.Parent = ghost
				end
			end

			ghost.Visible = current.moved and current.reorder and shelf.ghostPreview ~= nil
			ghost.Position = UDim2.fromOffset(point.X + 8, point.Y + 8)
		end, dragFinish, true)

		shelf.drag = {
			id = tileIds[button],
			start = start,
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = shelf.generation,
			layout = Read.copy(shelf.layoutPrefs),
			record = Read.copy(shelf.find(string.sub(tileIds[button], 6))),
			button = button,
			middle = middle,
			right = right,
			reorder = sort or plainLeft,
			sortOnly = sort and not plainLeft,
			moved = false,
		}
	end
	shelf.dragPress = dragPress

	scope:addCleanup(shelf.cancelDrag)
	shelf.registry.control(showHidden, scope, "Color.Shelf.Hidden", "Show hidden", "Color", nil, toggleHidden)
	scope:track(showHidden.Activated:Connect(toggleHidden))
end

return Dragging
