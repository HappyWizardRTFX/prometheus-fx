--!strict
-- Records, saves and resets keyboard shortcuts.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local Context = require(script.Parent.Context)

local ShortcutEditing = {}

-- Records a new shortcut and solves conflicts.
function ShortcutEditing.create(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local shortcutPort = window.shortcutPort
	local frame = window.frame
	local searching = window.searching
	local help = window.help
	local clearKeyConflicts = window.clearKeyConflicts
	local presentKeyConflict = window.presentKeyConflict

	window.actionLabels = Names.labels
	local keyOwner = { closed = false, message = "", emit = function() end }
	window.keyOwner = keyOwner
	scope:addCleanup(function()
		keyOwner.closed = true
	end)

	local function beginBinding(name: string): boolean
		if not window.bindings[name] or not frame.Visible or (window.page ~= "Keys" and not searching()) then
			return false
		end

		if searching() and window.searchView and window.searchView.box:IsFocused() then
			window.searchView.box:ReleaseFocus(false)
		end

		clearKeyConflicts()
		window.keyEpoch += 1
		window.editAction = name
		help.Text = "Press a key · Esc cancels"
		window.render()

		if searching() then
			return true
		end

		local row = window.keyRows[name]
		local scroller = window.pages.Keys

		if window.bindingReveal then
			window.bindingReveal:Disconnect()
		end

		local epoch = window.keyEpoch
		window.bindingReveal = game:GetService("RunService").Heartbeat:Once(function()
			if epoch ~= window.keyEpoch or scope.destroyed or not frame.Visible or window.page ~= "Keys" then
				return
			end

			window.bindingReveal = nil
			local relativeY = PanelScale.logicalPosition(row, scroller).Y
			local viewport = PanelScale.logicalSize(scroller).Y
			if relativeY < 0 or relativeY + PanelScale.logicalSize(row).Y > viewport then
				local scroll = PanelScale.canvasPosition(scroller)
				PanelScale.setCanvasPosition(
					scroller,
					Vector2.new(scroll.X, math.max(0, scroll.Y + relativeY - 4))
				)
			end
		end)

		return true
	end
	window.beginBinding = beginBinding

	local function writeBinding(name: string, chord: string, resolution: string?): boolean
		if window.keySaving then
			help.Text = "Shortcuts are saving; try again."
			return false
		end

		local epoch = window.keyEpoch
		local function current(): boolean
			return not scope.destroyed
				and frame.Parent ~= nil
				and frame.Visible
				and (window.page == "Keys" or searching())
				and window.keyEpoch == epoch
		end

		if not current() then
			return false
		end

		local plan, conflictMessage = Names.plan(prefs.shortcuts, name, chord, resolution)
		if not plan then
			if searching() then
				window.reveal("Keys", "KeyRow" .. name)
			end

			presentKeyConflict(name, chord, conflictMessage or "Choose another shortcut.")
			window.render()
			return false
		end

		local expected, desired = {}, {}
		local changes = 0

		for _, id in Names.list(plan) do
			if plan[id] ~= (prefs.shortcuts[id] or "") then
				expected[id], desired[id] = prefs.shortcuts[id] or "", plan[id]
				changes += 1
			end
		end

		local saved, problem = true, nil
		window.keySaving = true
		help.Text = "Saving local shortcut..."
		window.render()

		if shortcutPort then
			local ok, value, reason

			if shortcutPort.transaction then
				ok, value, reason = pcall(shortcutPort.transaction, expected, desired, current)
			elseif changes <= 1 then
				ok, value, reason = pcall(shortcutPort.write, name, prefs.shortcuts[name], chord, current)
			else
				ok, value, reason = true, false, "Atomic shortcut changes are unavailable."
			end

			saved, problem = ok and value == true, if ok then reason else "Shortcut save failed; try again."
		else
			for _, id in Names.list(plan) do
				prefs.shortcuts[id] = plan[id]
			end

			window.save()
		end

		window.keySaving = false

		if not current() then
			if not scope.destroyed and frame.Parent and frame.Visible then
				window.render()
			end

			return saved
		end

		if saved then
			clearKeyConflicts()
			window.editAction = nil
			window.keyEpoch += 1
			help.Text = "Local shortcut saved."
		else
			help.Text = problem or "Shortcut save is unconfirmed; try again."
		end

		window.render()
		return saved
	end
	window.writeBinding = writeBinding

	window.resolveKeyConflict = function(mode: string): boolean
		if mode == "Cancel" then
			clearKeyConflicts()
			window.editAction = nil
			window.keyEpoch += 1
			help.Text = "Shortcut change cancelled."
			window.render()

			return true
		end

		local pending = window.pendingKey
		if not pending or window.keyEpoch ~= pending.epoch or (mode ~= "Swap" and mode ~= "TurnOff") then
			return false
		end

		if
			prefs.shortcuts[pending.name] ~= pending.before
			or prefs.shortcuts[pending.other] ~= pending.otherBefore
			or Names.conflict(prefs.shortcuts, pending.name, pending.chord) ~= pending.other
		then
			presentKeyConflict(pending.name, pending.chord, "Bindings changed. Review this choice again.")
			window.render()
			return false
		end

		return writeBinding(pending.name, pending.chord, mode)
	end
end

-- Resets all shortcuts at once.
function ShortcutEditing.createReset(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local input = window.input
	local shortcutPort = window.shortcutPort

	local resetAll = Gui.button(
		window.pages.Keys,
		"Reset all shortcuts",
		{ Name = "ResetAllShortcuts", Size = UDim2.new(1, -6, 0, 30), ZIndex = 93 }
	)
	window.resetAll = resetAll
	window.add("Keys", resetAll, 30)

	local function resetShortcuts(anchor: TextButton?)
		if not input or not resetAll.Active then
			return false
		end

		local target = anchor or resetAll

		return require(script.Parent.Parent.ConfirmDialog).get(input).show(
			target,
			"Reset all shortcuts?",
			"Restore the original local shortcuts.",
			"Reset",
			function(yes)
				if not yes then
					return true
				end

				if window.keySaving or scope.destroyed then
					return false
				end

				window.keyEpoch += 1
				window.editAction = nil
				window.clearKeyConflicts()

				if shortcutPort and shortcutPort.transaction then
					local before, after = {}, {}

					for _, id in Names.list(prefs.shortcuts) do
						local old, default = prefs.shortcuts[id] or "", Preferences.defaults[id] or ""
						if old ~= default then
							before[id], after[id] = old, default
						end
					end

					if not next(after) then
						window.render()
						return true
					end

					local epoch = window.keyEpoch
					window.keySaving = true
					window.render()

					local ok, result, _reason = pcall(shortcutPort.transaction, before, after, function()
						return not scope.destroyed
							and window.keyEpoch == epoch
							and window.frame.Visible
							and (window.page == "Keys" or window.searching())
					end)

					window.keySaving = false

					if not scope.destroyed then
						window.render()
					end

					return ok and result == true
				end

				for _, id in Names.list(prefs.shortcuts) do
					if
						(prefs.shortcuts[id] or "") ~= (Preferences.defaults[id] or "")
						and not window.writeBinding(id, Preferences.defaults[id] or "")
					then
						return false
					end
				end

				return true
			end,
			target
		)
	end
	window.resetShortcuts = resetShortcuts

	Registry.control(resetAll, scope, "Keys.ResetAll", resetAll.Text, "Keys", "ResetBinding", function()
		return resetShortcuts()
	end)

	scope:track(resetAll.Activated:Connect(function()
		resetShortcuts()
	end))
end

return ShortcutEditing
