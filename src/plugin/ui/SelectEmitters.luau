--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Action = require(script.Parent.ActionLease)
local Confirm = require(script.Parent.ConfirmDialog)
local Selector = require(script.Parent.Parent.studio.ExplorerSelect)

local Menu = {}
function Menu.new(
	_host: Frame,
	rail: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	controller: Selector.Controller,
	beforeOpen: () -> boolean?,
	hint: (GuiObject, string) -> (),
	feedback: ((string, boolean, GuiObject) -> ())?,
	prepareSelection: ((Selector.Snapshot, number) -> (() -> ())?)?
)
	local button = Gui.button(rail, "", { Name = "SelectEmitters", Size = UDim2.fromOffset(28, 28) })
	button.AnchorPoint = Vector2.new(0, 1)
	Icons.mount(button, "SelectEmitters", Gui.colors.muted, 16)
	button:SetAttribute("PFXOwnHoverStroke", true)

	local caption = Gui.label(rail, {
		Name = "SelectLabel",
		Text = "Select",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromOffset(40, 12),
	})

	hint(button, "Select nearby emitters. Right-click to return to the last single emitter.")
	local epoch = 0
	local pending: Selector.Snapshot? = nil
	local releasePrepared: (() -> ())? = nil
	local message = ""
	local dialog = Confirm.get(input)
	local owner = { closed = false, message = "", emit = function() end }

	local function discardPrepared()
		if releasePrepared then
			releasePrepared()
			releasePrepared = nil
		end
	end

	local function close()
		epoch += 1
		pending = nil
		discardPrepared()
		dialog.dismiss(button)
	end

	local confirmSnapshot: (Selector.Snapshot) -> boolean
	confirmSnapshot = function(snapshot: Selector.Snapshot): boolean
		local generation = epoch
		pending = snapshot
		local count = #(snapshot.selection or snapshot.members)
		local description = if snapshot.selection then " objects?" else " emitters?"
		local shown = dialog.show(
			button,
			"Select " .. count .. description,
			"Studio may pause for a few seconds.",
			"Select",
			function(accepted)
				if owner.closed or generation ~= epoch then
					return false
				end

				pending = nil

				if not accepted then
					discardPrepared()
					return true
				end

				local cleanup = releasePrepared
				releasePrepared = nil
				local ok, applied, fresh, problem, changed = pcall(controller.apply, controller, snapshot)

				if cleanup then
					cleanup()
				end

				if not ok then
					error(applied, 0)
				end

				message = problem

				if fresh then
					return confirmSnapshot(fresh)
				end

				if feedback then
					feedback(message, changed == true, button)
				end

				return applied
			end,
			button
		)

		if shown and prepareSelection then
			releasePrepared = prepareSelection(snapshot, count)
		end

		return shown
	end

	local function request(mode: string): boolean
		if
			owner.closed
			or (mode ~= "Parent" and mode ~= "All" and mode ~= "Recall")
			or beforeOpen() == false
		then
			return false
		end

		local snapshot = controller:capture(mode)
		if not snapshot then
			return false
		end

		if #(snapshot.selection or snapshot.members) > 2000 and not controller:already(snapshot) then
			return confirmSnapshot(snapshot)
		end

		local applied, fresh, problem, changed = controller:apply(snapshot)
		message = problem

		if fresh then
			return confirmSnapshot(fresh)
		end

		if feedback then
			feedback(message, changed == true, button)
		end

		return applied
	end

	local function press(event: InputObject): boolean
		if not Input.isPress(event.UserInputType) or input:isBlocked(event, button) then
			return false
		end

		local mode = if input:matches("selectAll", event, "click", button)
			then "All"
			elseif input:matches("selectNear", event, "click", button) then "Parent"
			elseif Input.isButton(event, "Right") and not input:modified(event) then "Recall"
			else nil
		if mode == nil or not input:claimPress(event) then
			return false
		end

		local generation = epoch
		input:begin(event, button, function() end, function(cancelled)
			if
				not cancelled
				and generation == epoch
				and input:inside(button)
				and not input:modalBlocked(button)
			then
				request(mode)
			end
		end)

		return true
	end

	scope:track(button.InputBegan:Connect(press))
	Action.bind(
		button,
		scope,
		input,
		function()
			return { owner = owner, epoch = epoch, revision = epoch }
		end,
		function()
			return epoch
		end,
		function()
			return true
		end,
		function()
			return request("Parent")
		end,
		nil,
		function(event)
			return event.UserInputType == Enum.UserInputType.Keyboard
		end
	)

	scope:track(input.widget.WindowFocusReleased:Connect(close))
	scope:addCleanup(function()
		close()
		owner.closed = true
		controller:close()
	end)

	return {
		button = button,
		caption = caption,
		controller = controller,
		press = press,
		close = close,
		request = request,

		pending = function()
			return pending
		end,

		message = function()
			return message
		end,
	}
end

return Menu
