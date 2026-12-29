--!strict
-- Opens and closes the window and switches pages.
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Input = require(script.Parent.Parent.InputAdapter)
local Accuracy = require(script.Parent.Parent.Parent.editor.FitAccuracy)
local Context = require(script.Parent.Context)

local WindowActions = {}

-- Switching pages and choosing the accuracy.
function WindowActions.createNavigation(window: Context.Context)
	local scope = window.scope
	local toleranceChanged = window.toleranceChanged
	local accuracy = window.accuracy
	local shortcutPort = window.shortcutPort
	local defaultValue = window.defaultValue
	local mouseView = window.mouseView

	window.setPage = function(name: string): boolean
		window.examples.close()
		local descriptor = window.context()

		if name == "Curve" or name == "Color" then
			if descriptor.label ~= name then
				return false
			end

			name = "Editor"
		elseif name == "Editor" then
			name = descriptor.page
		end

		if
			((name == "Emitter" or name == "Texture") and descriptor.page ~= name)
			or not window.pages[name]
			or not window.settle()
		then
			return false
		end

		if window.searchView then
			-- Choosing any tab leaves search; Esc is the path that restores the old tab.
			window.searchView.deactivate()
		end

		if name == "Diagnostics" and window.page ~= "Diagnostics" then
			window.diagnosticsReturn = window.page
		end

		if name == "Mouse" then
			mouseView.ensure()
		end

		mouseView.close()
		window.clearKeyConflicts()
		window.page, window.editAction = name, nil
		window.keyEpoch += 1

		if name == "Keys" and shortcutPort then
			local epoch = window.keyEpoch
			local read, problem = shortcutPort.read()

			if scope.destroyed or window.keyEpoch ~= epoch then
				return false
			end

			if not read then
				window.help.Text = problem or "Shortcut settings are unavailable."
			end
		end

		window.render()
		return true
	end

	window.chooseAccuracy = function(mode: string): boolean
		if not window.settle() or not accuracy or not accuracy.choose(mode) then
			return false
		end

		window.render()
		return true
	end

	Cards.favoriteNumber({ window.tolerance }, "FitTolerance", "Fit accuracy", function()
		return window.prefs.tolerance
	end, function(value)
		if not window.settle() then
			return false
		end

		local applied = Accuracy.clamp(value, defaultValue())
		if toleranceChanged(applied) == false then
			return false
		end

		window.render()
		return true
	end, Gui.number)

	local function resetTolerance()
		if not window.settle() then
			return
		end

		if toleranceChanged(defaultValue(), false) == false then
			return
		end

		window.numericHelp.Text = ""
		window.render()
	end
	window.resetTolerance = resetTolerance

	scope:track(window.reset.Activated:Connect(resetTolerance))
end

-- Opening, closing and clicks outside.
function WindowActions.create(window: Context.Context)
	local input = window.input
	local frame = window.frame
	local examples = window.examples
	local shield = window.shield
	local sizing = window.sizing
	local panelSize = window.panelSize
	local mouseView = window.mouseView

	window.lastClose = "No Settings close recorded."
	local function close()
		if input then
			local dialog = require(script.Parent.Parent.ConfirmDialog).get(input)

			dialog.dismiss(frame)
			dialog.dismiss(window.resetAll)
			dialog.dismiss(window.resetPreferences)
		end

		if frame.Visible then
			window.lastClose = debug.traceback("Settings close", 2)

			if input and input.wheelDiagnostics and input.wheelDiagnostics.enabled() then
				print("[PFX Settings] " .. window.lastClose)
			end
		end

		window.clearKeyConflicts()
		mouseView.close()
		window.showTricks(false)
		window.layoutPictures.clear()
		examples.close()

		if window.searchView then
			window.searchView.deactivate()
		end

		window.keyEpoch += 1

		if input and input.wheel then
			input.wheel.finish(false)
		end

		sizing.watch(false)

		if input then
			input:finish(true)
		end

		if window.toleranceDraft then
			window.toleranceDraft.cancel()
		end

		panelSize.draft.cancel()
		window.growDraft.cancel()
		window.growValue:ReleaseFocus(false)
		window.growBefore, window.growShown = nil, nil
		panelSize.percent:ReleaseFocus(false)
		window.tolerance:ReleaseFocus(false)

		window.editAction, frame.Visible, shield.Visible = nil, false, false
	end
	window.close = close

	local function open()
		window.keyEpoch += 1

		if window.searchView then
			window.searchView.deactivate()
		end

		sizing.reconcile()
		window.page = window.context().page
		window.pages[window.page].CanvasPosition = Vector2.zero
		window.numericHelp.Text = ""
		window.render()
		frame.Visible, shield.Visible = true, true

		sizing.watch(true)
	end
	window.open = open

	local function ownsCapture(): boolean
		local surface = if input then input.activeSurface else nil
		return input ~= nil
			and input.active
			and (sizing.active() or (surface ~= nil and surface:IsDescendantOf(frame)))
	end
	window.ownsCapture = ownsCapture

	local function contains(): boolean
		return ownsCapture() or sizing.contains()
	end
	window.contains = contains

	local function dismiss(event: InputObject)
		if examples.outside(event, shield) or mouseView.route(event) then
			return
		end

		if not frame.Visible or not Input.isPress(event.UserInputType) then
			return
		end

		if contains() then
			return
		end

		if input then
			if not input:claimPress(event) then
				return
			end

			input:blockPress(event)
		end

		if window.settle() then
			close()
		end
	end
	window.dismiss = dismiss

	window.scope:track(shield.InputBegan:Connect(dismiss))

	window.closeButton = Gui.button(frame, "Close", {
		Name = "CloseSettings",
		Position = UDim2.new(1, -60, 0, 7),
		Size = UDim2.fromOffset(48, 26),
		TextSize = 10,
		ZIndex = 92,
	})
end

-- Follows the size of the panel and cleans up.
function WindowActions.connect(window: Context.Context)
	local scope = window.scope
	local frame = window.frame

	scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if not frame.Visible or scope.destroyed then
			return
		end

		if window.layoutRequested then
			window.layoutRequested()
			return
		end

		if window.layoutPending then
			return
		end

		local revision = window.layoutRevision
		window.layoutPending = game:GetService("RunService").Heartbeat:Once(function()
			-- Deferred delivery may already have queued this disconnected callback.
			if revision ~= window.layoutRevision then
				return
			end

			window.layoutPending = nil

			if not scope.destroyed and frame.Parent and frame.Visible then
				window.layout()
			end
		end)
	end))

	scope:addCleanup(function()
		window.cancelLayout()

		if window.bindingReveal then
			window.bindingReveal:Disconnect()
			window.bindingReveal = nil
		end

		window.layoutRequested = nil
	end)
end

return WindowActions
