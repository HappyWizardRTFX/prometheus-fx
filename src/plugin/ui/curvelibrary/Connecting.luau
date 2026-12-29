--!strict
-- Reacts to scrolling, resizing and closing.

local Context = require(script.Parent.Context)

local Connecting = {}

-- Connects the events and shows the saved curves.
function Connecting.create(library: Context.Context)
	local view = library.view
	local input = library.input
	local scope = library.scope
	local list = library.list
	local shield = library.shield

	-- Semantic button ownership survives reorder; deleted buttons release their scopes.
	local function background(event: InputObject): boolean
		if not library.blankHeader() then
			return false
		end

		library.press(nil, event)
		return shield.Visible or library.drag ~= nil
	end
	library.background = background

	scope:track(list.InputBegan:Connect(background))
	scope:track(view.emptyTemplate.InputBegan:Connect(background))
	scope:track(library.undoButton.Activated:Connect(library.undo))
	scope:track(list:GetPropertyChangedSignal("CanvasPosition"):Connect(library.refreshImages))

	scope:track(list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if library.drag then
			input:finish(true)
		end

		library.refreshImages()
	end))

	scope:track(list:GetPropertyChangedSignal("Visible"):Connect(library.refreshImages))
	scope:track(list.AncestryChanged:Connect(library.refreshImages))
	scope:track(view.root:GetPropertyChangedSignal("Visible"):Connect(library.refreshImages))
	scope:track(input.widget:GetPropertyChangedSignal("Enabled"):Connect(library.refreshImages))

	scope:track(library.overlays:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if library.toast.Visible then
			library.placeToast()
		end

		if shield.Visible then
			library.placeMenu()
		end
	end))

	scope:addCleanup(function()
		library.closed = true
		library.dialog.dismiss(list)

		if library.drag then
			input:finish(true)
		end

		library.closeMenu()
		library.clearUndo(true)
		library.clearImages()
		library.clearGhost()
	end)

	library.read()
	library.rebuild()
end

return Connecting
