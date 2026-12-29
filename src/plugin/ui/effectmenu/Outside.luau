--!strict
-- Clicks outside, resizing and closing.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local GuiService = game:GetService("GuiService")
local Input = require(script.Parent.Parent.InputAdapter)
local Raster = require(script.Parent.Parent.ExampleRaster)
local MasterPalette = require(script.Parent.Parent.MasterPalette)
local RingView = require(script.Parent.Parent.RingMenuView)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Context = require(script.Parent.Context)

local Outside = {}

-- Connects everything that closes or moves the menu.
function Outside.create(menu: Context.Context)
	local scope = menu.scope
	local plus = menu.plus
	local plusVisual = menu.plusVisual
	local unfreeze = menu.unfreeze

	scope:track(menu.shield.InputBegan:Connect(function(event)
		if not Input.isPress(event.UserInputType) then
			return
		end

		menu.input:blockPress(event)

		if menu.dismissal then
			menu.dismissal:Disconnect()
			menu.dismissal = nil
		end

		if menu.model.draft then
			menu.submit(menu.capture("Close"))
		else
			menu.frame.Visible, menu.overlay.Visible = false, false
			local ownEpoch = menu.epoch
			local ownConnection: RBXScriptConnection? = nil
			ownConnection = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
				if ownEpoch ~= menu.epoch or menu.dismissal ~= ownConnection then
					return
				end

				if
					event.UserInputState == Enum.UserInputState.End
					or event.UserInputState == Enum.UserInputState.Cancel
				then
					menu.close()
				end
			end)
			menu.dismissal = ownConnection
		end
	end))

	scope:track(menu.widget.WindowFocusReleased:Connect(menu.close))
	scope:track(menu.host:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		menu.generation += 1
		unfreeze()

		if menu.opened then
			menu.refresh()
		end
	end))

	scope:track(menu.button:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
		if menu.opened then
			menu.refresh()
		end
	end))

	for _, scroller in { menu.body, menu.list } do
		scope:track(scroller:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			menu.generation += 1
			unfreeze()

			if menu.opened then
				menu.placeSubmenu()
				menu.requestPictures()
			end
		end))
	end

	scope:track(GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		if menu.opened then
			for _, row in menu.presetRows do
				menu.paintRow(row)
			end
		end
	end))

	scope:track(plus.MouseEnter:Connect(function()
		if plus.Active then
			plusVisual.BackgroundTransparency = 0
		end
	end))

	scope:track(plus.MouseLeave:Connect(function()
		plusVisual.BackgroundTransparency = 1
	end))
end

-- Stops everything when the panel closes, and draws the menu once.
function Outside.connect(menu: Context.Context)
	local scope = menu.scope
	local input = menu.input
	local shield = menu.shield
	local frame = menu.frame
	local jobs = menu.jobs

	if menu.anchor then
		-- Launcher uses its own native key domain; share the same semantic handler.
		local previousEvent: InputObject? = nil
		local function keyboard(event: InputObject)
			if Confirm.route(input, event) then
				return
			end

			if
				event == previousEvent
				or event.UserInputType ~= Enum.UserInputType.Keyboard
				or not menu.rail.Visible
			then
				return
			end

			previousEvent = event
			local modified = input:modified(event)
			menu.key(event.KeyCode.Name, modified)
		end

		menu.launcherKeyboard = keyboard
		local surfaces: { GuiObject } =
			{ menu.button, shield, frame, menu.body, menu.search, menu.name, menu.list, menu.submenu }
		for _, surface in surfaces do
			scope:track(surface.InputBegan:Connect(keyboard))
		end
	end

	scope:addCleanup(function()
		menu.close()
		menu.destroyed, menu.owner.closed = true, true

		for worker in jobs do
			pcall(task.cancel, worker)
		end

		table.clear(jobs)
		input.modals[shield] = nil
	end)

	pcall(function()
		local probe = Instance.new("Frame")
		probe:SetAttribute("PFXFixedPalette", true)
		probe.Parent = frame
		local palette = MasterPalette.new(probe, menu.config.appearance or Preferences.load(nil, 0.01))
		Raster.warm(RingView.style("Inner", palette.styleName()), palette.resolve)
		probe:Destroy()
	end)

	menu.refresh()
end

return Outside
