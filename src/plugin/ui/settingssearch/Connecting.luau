--!strict
-- Reacts to typing, clicks and keys.
local Tooltip = require(script.Parent.Parent.Tooltip)
local Theme = require(script.Parent.Parent.ThemeRegistry)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Connecting = {}

-- Connects the events.
function Connecting.create(search: Context.Context)
	local port = search.port
	local frame = search.frame
	local scope = search.scope
	local box = search.box
	local syncHeaderOutline = search.syncHeaderOutline
	local refresh = search.refresh
	local activate = search.activate
	local close = search.close

	scope:track(box:GetPropertyChangedSignal("Text"):Connect(function()
		if #box.Text > 80 then
			box.Text = string.sub(box.Text, 1, 80)
			return
		end

		refresh()
	end))

	scope:track(box.Focused:Connect(syncHeaderOutline))
	scope:track(box.FocusLost:Connect(function(_enter, cause: InputObject?)
		syncHeaderOutline()

		if search.active and not port.busy() and cause and cause.KeyCode == Enum.KeyCode.Escape then
			-- Studio may release focus before the router sees Escape; one press
			-- closes search only, never Settings as well.
			search.escapeStamp = os.clock()
			close()
		end
	end))

	scope:track(search.clear.Activated:Connect(function()
		if not search.active then
			return
		end

		if box.Text ~= "" then
			box.Text = ""
			box:CaptureFocus()
		else
			close()
		end
	end))

	local toggleButton: TextButton = port.controls.search
	Tooltip.attach(
		toggleButton,
		"Search settings (Ctrl+F) "
			.. Helpers.EMDASH
			.. " Find any setting in Curve, Emitter, Texture, Theme, Panel, Keys and Mouse.",
		scope
	)

	scope:track(toggleButton.Activated:Connect(function()
		activate()
	end))

	local observed = Theme.observe(frame, function()
		if search.active then
			task.defer(refresh)
		end
	end)
	if observed then
		scope:track(observed)
	end

	local function key(name: string, control: boolean): boolean
		if not frame.Visible then
			return false
		end

		if name == "F" and control then
			if port.busy() then
				return false
			end

			return activate()
		end

		if name == "Escape" then
			if os.clock() - search.escapeStamp < 0.3 then
				return true
			end

			if search.active and not port.busy() and box:IsFocused() then
				return close()
			end
		end

		return false
	end
	search.key = key
end

return Connecting
