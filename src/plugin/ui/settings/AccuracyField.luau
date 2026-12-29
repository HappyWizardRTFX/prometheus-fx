--!strict
-- The number field for a custom fit accuracy.
local Gui = require(script.Parent.Parent.Gui)
local Numeric = require(script.Parent.Parent.NumericControl)
local Arithmetic = require(script.Parent.Parent.Parent.editor.Arithmetic)
local Draft = require(script.Parent.Parent.TextDraft)
local Accuracy = require(script.Parent.Parent.Parent.editor.FitAccuracy)
local Context = require(script.Parent.Context)

local AccuracyField = {}

-- Connects typing and dragging of the number.
function AccuracyField.create(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local toleranceChanged = window.toleranceChanged
	local input = window.input
	local numericContext = window.numericContext
	local defaultValue = window.defaultValue
	local tolerance = window.tolerance
	local numericHelp = window.numericHelp
	local dragHelp = window.dragHelp

	local fallbackOwner = { closed = false, message = "", emit = function() end }
	window.toleranceControl = nil

	local function toleranceContext(): Draft.Context?
		if not window.frame.Visible then
			return nil
		end

		return if numericContext
			then numericContext()
			else { owner = fallbackOwner, epoch = 0, revision = 0, keyId = "Tolerance" }
	end

	window.toleranceDraft = Draft.bind(tolerance, scope, toleranceContext, function(text)
		if window.toleranceControl and window.toleranceControl.dragging then
			return true
		end

		local n, message = Arithmetic.evaluate(text, prefs.tolerance)
		if n and n == n and math.abs(n) < math.huge then
			local applied, limited = Accuracy.clamp(n, defaultValue())
			local low, high = Accuracy.range(defaultValue())
			numericHelp.Text = if limited then string.format("Limited to %g-%g", low, high) else dragHelp()
			numericHelp.Visible = tolerance.Visible

			if toleranceChanged(applied) == false then
				return false
			end

			tolerance.Text = Gui.number(prefs.tolerance)
			return true
		end

		numericHelp.Text = message or "Enter a finite value, or press Escape."
		numericHelp.Visible = true
		return false
	end, function()
		return prefs.tolerance
	end, function()
		local minimum = Accuracy.range(defaultValue())
		return minimum
	end)

	if input then
		local before = prefs.tolerance
		local captured: Draft.Context? = nil
		local lastOwn = before

		local function owns(): boolean
			local current = toleranceContext()

			return captured ~= nil
				and current ~= nil
				and current.owner == captured.owner
				and current.epoch == captured.epoch
				and current.revision == captured.revision
				and current.keyId == captured.keyId
		end

		window.toleranceControl = Numeric.attach(tolerance, input, scope, {
			read = function()
				return prefs.tolerance
			end,

			step = function()
				return defaultValue() / 10
			end,

			clamp = function(n)
				local applied, limited = Accuracy.clamp(n, defaultValue())
				local low, high = Accuracy.range(defaultValue())
				numericHelp.Text = if limited
					then string.format("Limited to %g-%g", low, high)
					else dragHelp()
				numericHelp.Visible = tolerance.Visible

				return applied
			end,

			beforeDrag = function()
				window.toleranceDraft.cancel()
				tolerance:ReleaseFocus(false)
			end,

			begin = function()
				before = prefs.tolerance
				lastOwn = before
				captured = toleranceContext()

				return captured ~= nil
			end,

			change = function(n)
				if not owns() then
					return false
				end

				prefs.tolerance = n
				lastOwn = n
				return true
			end,

			finish = function(cancel)
				if not owns() then
					captured = nil
					return
				end

				if cancel then
					if prefs.tolerance == lastOwn then
						prefs.tolerance = before
					end
				else
					toleranceChanged(prefs.tolerance)
				end

				captured = nil
				window.render()
			end,
		})

		window.toleranceDraft.enableLive(window.toleranceControl.options)
	end
end

return AccuracyField
