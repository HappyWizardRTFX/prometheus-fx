--!strict
local Scope = require(script.Parent.Scope)
local Cursor = require(script.Parent.CursorLease)

local WidgetCursor = {}
local arrow = "rbxasset://SystemCursors/Arrow"
local textCursor = "rbxasset://SystemCursors/IBeam"
local resizePause = 0.2

type Watch = (TextBox) -> ()

local owners: { [Instance]: Watch } = setmetatable({}, { __mode = "k" }) :: any

function WidgetCursor.watchText(box: TextBox)
	if not next(owners) then
		return
	end

	local parent = box.Parent
	while parent and not owners[parent] do
		parent = parent.Parent
	end

	if parent then
		owners[parent](box)
	end
end

function WidgetCursor.bind(
	widget: DockWidgetPluginGui,
	root: Frame,
	scope: Scope.Scope,
	cursor: Cursor.Lease,
	inside: (GuiObject) -> boolean
)
	local over, focusLost = false, false
	local resizedAt, draggedAt = -math.huge, -math.huge
	local drag: ("inside" | "ambiguous")? = nil
	local field: TextBox? = nil
	local fields: { [TextBox]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	local function leave()
		over, drag, field = false, nil, nil
		cursor.resting(nil)
	end

	local function fieldAtPointer(box: TextBox): boolean
		if not box.TextEditable or not box.Interactable or not inside(box) then
			return false
		end

		local node: Instance? = box
		while node and node ~= root do
			if
				node:IsA("GuiObject") and (not node.Visible or (node.ClipsDescendants and not inside(node)))
			then
				return false
			end

			node = node.Parent
		end

		return node == root
	end

	local function point()
		if scope.destroyed or not root.Visible or not widget.Enabled or not inside(root) then
			leave()
			return
		end

		-- Studio shows its own arrows while the edge of the window moves.
		if os.clock() - draggedAt < resizePause then
			leave()
			return
		end

		over, focusLost = true, false

		if not drag then
			if field and not fieldAtPointer(field) then
				field = nil
			end

			cursor.resting(if field then textCursor else arrow)
		end
	end

	local function textHover(box: TextBox, entering: boolean)
		if entering and box:IsDescendantOf(root) then
			field = box
			point()
		elseif field == box then
			field = nil

			if over then
				point()
			end
		end
	end

	local function watch(box: TextBox)
		if fields[box] then
			return
		end

		fields[box] = true
		box.MouseEnter:Connect(function()
			textHover(box, true)
		end)

		box.MouseLeave:Connect(function()
			textHover(box, false)
		end)
	end

	local function entered()
		-- Two indistinguishable native drags cannot identify the owner of a late drop.
		drag = if drag then "ambiguous" else "inside"
		cursor.resting(nil)
	end

	local function moved()
		if not drag then
			drag = "ambiguous"
			cursor.resting(nil)
		end
	end

	local function ended(inWidget: boolean)
		if not drag then
			return
		end

		local canResume = inWidget and drag == "inside" and not focusLost
		leave()

		if canResume and not scope.destroyed and widget.Enabled and root.Visible and inside(root) then
			-- Ordinary hover events may be suppressed throughout an asset drag.
			-- Only a delivered in-widget ending with a current hit can reclaim the cursor.
			for box in fields do
				if fieldAtPointer(box) then
					field = box
					break
				end
			end

			point()
		end
	end

	local function lost()
		focusLost = true
		leave()
	end

	owners[root] = watch

	for _, child in root:GetDescendants() do
		if child:IsA("TextBox") then
			watch(child)
		end
	end

	scope:track(root.MouseEnter:Connect(point))
	scope:track(root.MouseMoved:Connect(point))
	scope:track(root.MouseLeave:Connect(leave))

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local now = os.clock()

		-- One change is a new layout. Several in a row are a window edge being dragged.
		if now - resizedAt < resizePause then
			draggedAt = now
		end

		resizedAt = now
	end))

	scope:track(widget.WindowFocusReleased:Connect(lost))

	scope:track(widget.WindowFocused:Connect(function()
		focusLost = false
	end))

	scope:track(root.InputEnded:Connect(function(event)
		if event.UserInputType == Enum.UserInputType.MouseButton1 then
			ended(true)
		end
	end))

	scope:track(root.InputBegan:Connect(function(event)
		if event.KeyCode == Enum.KeyCode.Escape then
			ended(true)
		end
	end))

	scope:track(widget:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not widget.Enabled then
			lost()
		end
	end))

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			lost()
		end
	end))

	if widget.PluginDragEntered then
		scope:track(widget.PluginDragEntered:Connect(entered))
		scope:track(widget.PluginDragMoved:Connect(moved))

		scope:track(widget.PluginDragLeft:Connect(function()
			ended(false)
		end))

		scope:track(widget.PluginDragDropped:Connect(function()
			ended(true)
		end))
	end

	scope:addCleanup(function()
		owners[root] = nil
		leave()
	end)

	return { point = point, text = textHover, leave = leave }
end

return WidgetCursor
