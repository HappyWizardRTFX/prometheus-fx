--!strict
-- Typing and dragging the time of a stop.
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Arithmetic = require(script.Parent.Parent.Parent.editor.Arithmetic)
local Gui = require(script.Parent.Parent.Gui)
local Numeric = require(script.Parent.Parent.NumericControl)
local Draft = require(script.Parent.Parent.TextDraft)
local WheelSteps = require(script.Parent.Parent.WheelSteps)
local Chroma = require(script.Parent.Parent.Parent.editor.ColorChroma)
local Context = require(script.Parent.Context)

local TimeField = {}

-- Applies a typed time or color.
function TimeField.createDrafts(editor: Context.Context)
	local scope = editor.scope
	local perform = editor.perform
	local active = editor.active
	local context = editor.context

	editor.timeDraft = Draft.bind(editor.time, scope, context, function(text, keyId)
		local s, k = active()
		local n = Arithmetic.evaluate(text, if k then k.t else nil)
		if not s or not k or not n or k.id ~= keyId then
			return false
		end

		n = math.clamp(n, 0, 1)

		return n == k.t
			or perform({
				kind = "Move",
				keyId = k.id,
				ids = { [k.id] = true },
				dt = n - k.t,
				dv = 0,
				crossing = editor.crossing(),
			})
	end, function()
		local _, key = active()
		return if key then key.t else nil
	end)

	editor.hexDraft = Draft.bind(editor.hex, scope, context, function(text, keyId)
		local s, k = active()
		local ok, c = pcall(Color3.fromHex, text)
		if not s or not k or not ok or k.id ~= keyId then
			return false
		end

		local value = Gradient.at(s.document.source, table.find(s.document.source.channels.r.keys, k) or 1)
		if c.R == value.r and c.G == value.g and c.B == value.b then
			return true
		end

		Chroma.forget(k.id, s.document.id)
		return perform({ kind = "Edit", keyId = k.id, color = { r = c.R, g = c.G, b = c.B } })
	end)
end

-- Connects dragging of the time.
function TimeField.create(editor: Context.Context)
	local time = editor.time
	local timeLabel = editor.timeLabel
	local active = editor.active
	local timeDraft = editor.timeDraft

	editor.timeOwner = nil
	editor.timeToken = nil
	editor.timeKey = nil
	local timeEpoch = 0
	local fieldStrokeColor = Gui.tint("accent", Gui.colors.accent)
	editor.fieldStrokeColor = fieldStrokeColor

	time:SetAttribute("PFXCurveFieldHintMultiplier", 3)
	timeLabel:SetAttribute("PFXCurveFieldHintMultiplier", 3)

	local timeNumeric = Numeric.attach(time, editor.input, editor.scope, {
		caption = timeLabel,
		wheel = {
			hoverColor = fieldStrokeColor,
			showFocusStroke = true,

			steps = function()
				return WheelSteps.get("Time")
			end,

			prepare = function()
				if time:IsFocused() or timeDraft.retain() then
					if not timeDraft.commit() then
						return false
					end

					timeDraft.cancel()
					time:ReleaseFocus(false)
				end

				local s = active()
				if s and s.ending then
					s:settle()
				end

				return s ~= nil and not s.ending
			end,

			valid = function()
				local s, k = active()

				return s ~= nil
					and k ~= nil
					and s == editor.timeOwner
					and s.epoch == timeEpoch
					and k.id == editor.timeKey
					and s.operation ~= nil
					and s.operation.token == editor.timeToken
			end,
		},
		steps = { 0.1, 0.01, 0.001 },
		initialStep = 0.01,

		read = function()
			if editor.picker.frame.Visible then
				return nil
			end

			local _, k = active()
			return if k then k.t else nil
		end,

		beforeDrag = function()
			timeDraft.cancel()
			time:ReleaseFocus(false)
		end,

		step = function()
			return 0.01
		end,

		clamp = function(n)
			return math.clamp(n, 0, 1)
		end,

		begin = function()
			local s = active()
			if not s or not s:begin() then
				return false
			end

			editor.timeOwner = s
			editor.timeToken = if s.operation then s.operation.token else nil
			editor.timeKey = s.activeId
			timeEpoch = s.epoch

			return true
		end,

		change = function(n)
			local s, k = active()

			return s ~= nil
				and k ~= nil
				and s == editor.timeOwner
				and s.epoch == timeEpoch
				and k.id == editor.timeKey
				and s.operation ~= nil
				and s.operation.token == editor.timeToken
				and s:command({
					kind = "Move",
					ids = { [k.id] = true },
					keyId = k.id,
					dt = n - k.t,
					dv = 0,
					crossing = editor.crossing(),
				})
		end,

		finish = function(cancel)
			local s, token = editor.timeOwner, editor.timeToken
			editor.timeOwner, editor.timeToken, editor.timeKey = nil, nil, nil

			if s and s.operation and s.operation.token == token then
				if cancel or s ~= editor.getSession() then
					s:cancel()
				else
					s:commit()
				end
			end
		end,
	})
	editor.timeNumeric = timeNumeric

	timeDraft.enableLive(timeNumeric.options)
end

return TimeField
