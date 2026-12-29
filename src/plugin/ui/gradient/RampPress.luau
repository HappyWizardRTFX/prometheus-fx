--!strict
-- Pressing an empty place of the gradient.
local PanelScale = require(script.Parent.Parent.PanelScale)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local RampPress = {}

-- Creates the gesture.
function RampPress.create(editor: Context.Context)
	local input = editor.input
	local ramp = editor.ramp

	local blankAt: number? = nil
	local blankOwner: Session.Session? = nil
	local blankEpoch = 0
	local blankX = 0
	local function pressRamp(event: InputObject)
		if
			editor.picker.frame.Visible
			or (editor.rampLayout and editor.rampLayout.press(event))
			or input:isBlocked(event, ramp)
		then
			return
		end

		if not Input.isPress(event.UserInputType) then
			return
		end

		if not input:claimPress(event) or not editor.commitFields() then
			return
		end

		input:captureModifiers(event)
		local s = editor.getSession()
		if not s or s ~= editor.renderedSession or not s:isEditable() then
			return
		end

		if s.ending then
			s:settle()
		end

		local x = input:position(ramp).X
		local double = blankAt ~= nil
			and blankOwner == s
			and blankEpoch == s.epoch
			and os.clock() - blankAt < 0.28
			and math.abs(x - blankX) <= 8

		local gesture = input:snapshot(event, nil, ramp)
		if
			next(s.selection) ~= nil
			and MouseGestures.matches("deleteSelectedKeys", gesture, input.mouseSettings)
		then
			editor.deleteSelectedStops(s)
			blankAt, blankOwner = nil, nil
			return
		end

		local last = MouseGestures.matches("lastStopClick", gesture, input.mouseSettings)
			or (
				Input.isButton(event, "Left")
				and double
				and MouseGestures.held("lastStop", input.mouseSettings, input.modifiers)
			)
		if
			last
			or MouseGestures.matches("addStop", gesture, input.mouseSettings)
			or (Input.isButton(event, "Left") and double and not input:modified(event))
		then
			local t = math.clamp(x / math.max(1, PanelScale.logicalSize(ramp).X), 0, 1)

			for _, key in s.document.source.channels.r.keys do
				if math.abs(key.t - t) < 1e-6 then
					s:select({ [key.id] = true }, key.id)
					blankAt = nil
					return
				end
			end

			local chosen = if last then editor.lastPickerColor else nil
			local addedColor = if chosen then { r = chosen.R, g = chosen.G, b = chosen.B } else nil
			if editor.perform({ kind = "Add", t = t, color = addedColor }) then
				for _, key in s.document.source.channels.r.keys do
					if math.abs(key.t - t) < 1e-6 then
						s:select({ [key.id] = true }, key.id)
					end
				end
			end

			blankAt, blankOwner = nil, nil
			return
		end

		if not input:modified(event) and next(s.selection) ~= nil then
			-- A plain click on empty gradient space clears the stop selection.
			s:select({}, nil)
		end

		blankX, blankAt = x, os.clock()
		blankOwner, blankEpoch = s, s.epoch
	end
	editor.pressRamp = pressRamp

	editor.scope:track(ramp.InputBegan:Connect(pressRamp))
end

return RampPress
