--!strict
-- Search over all settings.
local PanelScale = require(script.Parent.Parent.PanelScale)
local SettingsSearch = require(script.Parent.Parent.SettingsSearch)
local Context = require(script.Parent.Context)

local SearchBox = {}

-- Creates the search and shows what it found.
function SearchBox.create(window: Context.Context)
	local scope = window.scope
	local accuracy = window.accuracy
	local frame = window.frame
	local examples = window.examples
	local pages = window.pages
	local mouseView = window.mouseView

	window.reveal = function(name: string, target: string?, before: (() -> ())?): boolean
		if not window.setPage(name) then
			return false
		end

		if before then
			before()
		end

		local scroller = pages[window.page]
		local object = if target and scroller then scroller:FindFirstChild(target, true) else nil
		if not object or not object:IsA("GuiObject") then
			return true
		end

		local row = object :: GuiObject
		game:GetService("RunService").Heartbeat:Once(function()
			if
				scope.destroyed
				or not frame.Visible
				or pages[window.page] ~= scroller
				or window.searching()
			then
				return
			end

			local relativeY = PanelScale.logicalPosition(row, scroller).Y
			local scroll = PanelScale.canvasPosition(scroller)
			PanelScale.setCanvasPosition(
				scroller,
				Vector2.new(scroll.X, math.max(0, scroll.Y + relativeY - 4))
			)
		end)

		return true
	end

	window.searchView = SettingsSearch.new({
		frame = frame,
		tabs = window.tabs,
		tabButtons = window.tabButtons,
		windowTitle = window.windowTitle,
		controls = window.scaleControls,
		scope = scope,
		input = window.input,
		prefs = window.prefs,
		examples = examples,
		mouseView = mouseView,
		invoke = window.invoke,

		chooseAccuracy = function(mode: string): boolean
			return window.chooseAccuracy(mode)
		end,

		accuracyMode = function(): string
			return if accuracy then accuracy.mode() else "Custom"
		end,

		toggleValue = function(name: string): boolean
			return window.toggleState()[name] == true
		end,

		context = window.context,

		currentPage = function(): string
			return window.page
		end,

		prepare = function(): boolean
			if not window.settle() then
				return false
			end

			examples.close()
			mouseView.close()
			window.clearKeyConflicts()
			window.editAction = nil
			window.keyEpoch += 1

			return true
		end,

		busy = function(): boolean
			return window.editAction ~= nil
				or examples.current() ~= nil
				or window.ownsCapture()
				or mouseView.recording() ~= nil
		end,

		render = function()
			window.render()
		end,

		reveal = window.reveal,
		beginBinding = window.beginBinding,
		removeBinding = window.removeBinding,

		recordingAction = function(): string?
			return window.editAction
		end,

		keySaving = function(): boolean
			return window.keySaving
		end,

		resetAllSettings = window.requestReset,
		resetAllShortcuts = window.resetShortcuts,

		canResetShortcuts = function(): boolean
			return window.resetAll.Active
		end,

		resetMouse = function(anchor: TextButton?): boolean
			return mouseView.requestReset(anchor)
		end,

		runtimePort = window.runtimePort,
	})
end

return SearchBox
