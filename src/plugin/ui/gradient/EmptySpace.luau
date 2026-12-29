--!strict
-- Pressing next to the gradient clears the selection.
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local EmptySpace = {}

-- Creates and connects the gesture.
function EmptySpace.create(editor: Context.Context)
	local input = editor.input
	local scope = editor.scope
	local root = editor.root
	local stopLayer = editor.stopLayer
	local picker = editor.picker

	local function visibleInsideRoot(control: GuiObject): boolean
		local current: Instance? = control
		while current and current ~= root do
			if current:IsA("GuiObject") and not current.Visible then
				return false
			end

			current = current.Parent
		end

		return current == root
	end

	local function hitInteractiveControl(): boolean
		for _, descendant in root:GetDescendants() do
			if
				(descendant:IsA("GuiButton") or descendant:IsA("TextBox"))
				and visibleInsideRoot(descendant)
				and input:inside(descendant)
			then
				return true
			end
		end

		return false
	end

	local function deferEmptySpacePress(zone: GuiObject, event: InputObject, checkControls: boolean)
		if picker.frame.Visible or not Input.isPress(event.UserInputType) or input:isBlocked(event, zone) then
			return
		end

		input:captureModifiers(event)
		local gesture = input:snapshot(event, nil, zone)
		local deleteSelected = MouseGestures.matches("deleteSelectedKeys", gesture, input.mouseSettings)
		local plain = not input:modified(event)
		if not plain and not deleteSelected then
			return
		end

		task.defer(function()
			local s = editor.getSession()
			if not s or s ~= editor.renderedSession or next(s.selection) == nil or picker.frame.Visible then
				return
			end

			if checkControls and (input.active or hitInteractiveControl()) then
				return
			end

			if not input:claimPress(event) then
				return
			end

			if s.ending then
				s:settle()
			end

			if not editor.commitFields() then
				return
			end

			if deleteSelected then
				if s:isEditable() then
					editor.deleteSelectedStops(s)
				end
			else
				s:select({}, nil)
			end
		end)
	end
	editor.deferEmptySpacePress = deferEmptySpacePress

	-- A plain click on empty stop-band or inspector space clears the stop selection
	-- with any mouse button; deleteSelectedKeys also works there. Controls keep ownership.
	scope:track(stopLayer.InputBegan:Connect(function(event: InputObject)
		deferEmptySpacePress(stopLayer, event, false)
	end))

	scope:track(root.InputBegan:Connect(function(event: InputObject)
		deferEmptySpacePress(root, event, true)
	end))
end

return EmptySpace
