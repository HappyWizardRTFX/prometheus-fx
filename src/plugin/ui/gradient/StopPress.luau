--!strict
-- Pressing and dragging a stop.
local PanelScale = require(script.Parent.Parent.PanelScale)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Input = require(script.Parent.Parent.InputAdapter)
local ColorGesture = require(script.Parent.Parent.Parent.editor.ColorGesture)
local ColorBrightnessGesture = require(script.Parent.Parent.Parent.editor.ColorBrightnessGesture)
local StopLayout = require(script.Parent.Parent.ColorStopLayout)
local Context = require(script.Parent.Context)

local StopPress = {}

-- When a stop was last clicked, for noticing a double-click.
type LastClick = { at: number }

local brightnessDragSteps = { base = 0.02, shift = 0.1, ctrl = 0.005 }

-- Drags up or down to change how bright the stop is.
local function dragBrightness(editor: Context.Context, s: Session.Session, key: Types.Key, event: InputObject)
	local input = editor.input

	local gesture = ColorBrightnessGesture.begin(s, key.id)
	if not gesture then
		return
	end

	input:begin(event, editor.stopLayer, function(_, delta)
		local steps, modifiers = brightnessDragSteps, input.modifiers
		local step = if MouseGestures.held("small", input.mouseSettings, modifiers)
			then steps.ctrl
			else if MouseGestures.held("big", input.mouseSettings, modifiers)
				then steps.shift
				else steps.base
		if not gesture.move(delta.Y, step) then
			input:finish(true)
		end
	end, gesture.finish, true)
end

-- Takes one stop out of the selection.
local function unselect(
	editor: Context.Context,
	s: Session.Session,
	key: Types.Key,
	ids: { [string]: boolean }
)
	ids[key.id] = nil
	local activeId = if s.activeId and ids[s.activeId] then s.activeId else nil
	if not activeId then
		for _, candidate in s.document.source.channels.r.keys do
			if ids[candidate.id] then
				activeId = candidate.id
				break
			end
		end
	end

	editor.previousId = nil
	s:select(ids, activeId)
end

-- Drags the selected stops. Without a drag this is a click.
local function dragStops(
	editor: Context.Context,
	s: Session.Session,
	key: Types.Key,
	ids: { [string]: boolean },
	marker: TextButton,
	event: InputObject,
	how: { duplicate: boolean, shift: boolean, count: number },
	lastClick: LastClick
)
	local duplicate, shift, count = how.duplicate, how.shift, how.count
	local input = editor.input
	local ramp = editor.ramp
	local stopLayer = editor.stopLayer
	local stopStrip = editor.stopStrip

	local gesture = ColorGesture.begin(s, key.id, duplicate, editor.crossing(), editor.snap(), ids)
	if not gesture then
		return
	end

	-- A plain click on a member of a group, released without dragging,
	-- narrows the selection to that point (and arms its double-click).
	local narrow, moved = not duplicate and not shift and count > 1, false
	local held: StopLayout.Held? = nil
	local began = input:position(stopLayer)
	local lastPoint = began
	local function sample(point: Vector2, delta: Vector2)
		lastPoint = point

		if not moved and math.abs(delta.X) >= 1 then
			moved = true
			editor.previousId = nil
			input:forgetClick(marker)
		end

		local width = math.max(1, PanelScale.logicalSize(ramp).X)
		local dt = delta.X / width
		local escaped = false

		if held then
			if not held.detached then
				local candidateTime = gesture.timeAt(dt)
				if candidateTime then
					escaped = StopLayout.updateHold(held, candidateTime, width, PanelScale.scaleOf(ramp))
				end
			end

			if held.detached then
				dt = PanelScale.mapPoint(point, stopLayer, ramp).X / width - key.t
			end
		end

		gesture.move(dt)

		if escaped then
			-- A snapped or clamped sample can detach without changing the document.
			s:emit()
		end
	end

	input:begin(
		event,
		stopLayer,
		sample,
		function(cancel)
			if held and not cancel then
				local point = input:position(stopLayer)
				local size = PanelScale.logicalSize(stopLayer)
				point = Vector2.new(math.clamp(point.X, 0, size.X), math.clamp(point.Y, 0, size.Y))
				local delta = point - began
				if point ~= lastPoint and (moved or delta.Magnitude >= 6) then
					sample(point, delta)
				end
			end

			stopStrip.holdStop(nil, nil)
			gesture.finish(cancel)

			if narrow and not cancel and not moved and not s.closed and editor.getSession() == s then
				s:select({ [key.id] = true }, key.id)
				editor.previousId, lastClick.at = key.id, os.clock()
			end
		end,
		nil,
		function()
			return duplicate and not MouseGestures.held("copy", input.mouseSettings, input.modifiers)
		end
	)

	if not duplicate and count == 1 then
		held = stopStrip.holdStop(key.id, s)
	end
end

-- A copy of the selection.
local function selectedStops(s: Session.Session): { [string]: boolean }
	local ids: { [string]: boolean } = {}

	for _, candidate in s.document.source.channels.r.keys do
		if s.selection[candidate.id] then
			ids[candidate.id] = true
		end
	end

	return ids
end

-- Creates the gesture.
function StopPress.create(editor: Context.Context)
	local input = editor.input
	local getSession = editor.getSession
	local perform = editor.perform
	local openPicker = editor.openPicker

	local lastClick: LastClick = { at = 0 }
	editor.renderedSession = nil
	editor.selectFirst = false

	-- Delete every selected stop in one step; with all selected, keep the first.
	local function deleteSelectedStops(s: Session.Session): boolean
		local keys = s.document.source.channels.r.keys
		local ids: { [string]: boolean } = {}
		local count, first = 0, nil :: Types.Key?

		for _, key in keys do
			if s.selection[key.id] then
				ids[key.id] = true
				count += 1
			end

			if not first or key.t < first.t then
				first = key
			end
		end

		if count == 0 then
			return false
		end

		if count >= #keys and first then
			ids[first.id] = nil
			count -= 1
		end

		local anyId: string? = next(ids)
		if count == 0 or not anyId then
			return false
		end

		return perform({ kind = "Delete", keyId = anyId, ids = ids })
	end
	editor.deleteSelectedStops = deleteSelectedStops

	local function press(marker: TextButton, event: InputObject)
		if not Input.isPress(event.UserInputType) or input:isBlocked(event) then
			return
		end

		if input.active and input.state ~= "Wheel" then
			return
		end

		local pressedSession = getSession()
		local pressedEpoch = if pressedSession then pressedSession.epoch else -1
		local id = marker:GetAttribute("KeyId")

		if not input:claimPress(event) then
			return
		end

		if input.state == "Wheel" then
			input:finish(false)
		end

		if not editor.commitFields() then
			return
		end

		input:captureModifiers(event)
		input:blur()
		local s = getSession()

		if editor.picker.frame.Visible then
			return
		end

		if s and s.ending then
			s:settle()
		end

		if
			not s
			or s ~= pressedSession
			or s.epoch ~= pressedEpoch
			or s ~= editor.renderedSession
			or not s:isEditable()
		then
			return
		end

		local key: Types.Key? = nil

		for _, candidate in s.document.source.channels.r.keys do
			if candidate.id == id then
				key = candidate
				break
			end
		end

		if not key then
			return
		end

		if input:matches("lightness", event, "drag", marker) then
			editor.previousId = nil
			s:select({ [key.id] = true }, key.id)
			dragBrightness(editor, s, key, event)

			return
		end

		if next(s.selection) ~= nil and input:matches("deleteSelectedKeys", event, nil, marker) then
			editor.previousId = nil
			deleteSelectedStops(s)
			return
		end

		if input:matches("deleteStop", event, nil, marker) then
			editor.previousId = nil
			perform({
				kind = "Delete",
				keyId = key.id,
				ids = if s.selection[key.id] then table.clone(s.selection) else nil,
			})

			return
		end

		if input:matches("editStop", event, nil, marker) then
			s:select({ [key.id] = true }, key.id)
			openPicker()
			return
		end

		if not Input.isButton(event, "Left") then
			return
		end

		local duplicate = MouseGestures.held("copy", input.mouseSettings, input.modifiers)

		-- Ctrl + click also adds a stop to the selection unless Ctrl is the copy key.
		local ctrl = input.modifiers.LeftControl == true or input.modifiers.RightControl == true
		local shift = not duplicate
			and (MouseGestures.held("colorMulti", input.mouseSettings, input.modifiers) or ctrl)

		local ids = selectedStops(s)

		if shift and ids[key.id] then
			unselect(editor, s, key, ids)
			return
		end

		if duplicate or (not shift and not ids[key.id]) then
			ids = {}
		end

		ids[key.id] = true
		s:select(ids, key.id)
		local count = 0

		for _ in ids do
			count += 1
		end

		if
			not duplicate
			and not shift
			and count == 1
			and MouseGestures.value("editStop", input.mouseSettings) == "Left double-click"
			and editor.previousId == key.id
			and os.clock() - lastClick.at < 0.28
		then
			editor.previousId = nil
			openPicker()
			return
		end

		editor.previousId = if shift or count > 1 then nil else key.id
		lastClick.at = os.clock()
		dragStops(
			editor,
			s,
			key,
			ids,
			marker,
			event,
			{ duplicate = duplicate, shift = shift, count = count },
			lastClick
		)
	end
	editor.press = press
end

return StopPress
