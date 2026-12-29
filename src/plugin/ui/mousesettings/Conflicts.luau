--!strict
-- Two actions on the same gesture.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local ConflictView = require(script.Parent.Parent.BindingConflictView)
local Context = require(script.Parent.Context)

local Conflicts = {}

-- Creates the functions about conflicts.
function Conflicts.create(mouse: Context.Context)
	local prefs = mouse.prefs
	local invoke = mouse.invoke
	local redraw = mouse.redraw
	local views = mouse.views

	local function clearWarnings()
		for _, v in views do
			if v.conflict then
				v.conflict.clear()
			end

			v.pending, v.pendingBefore, v.pendingOther, v.pendingOtherBefore = nil, nil, nil, nil
			v.root:SetAttribute("MouseExtraHeight", 0)
		end
	end
	mouse.clearWarnings = clearWarnings

	local function layoutConflict(v: Context.RowView)
		if v.conflict then
			v.conflict.layout(v.headerHeight or 40)
		end
	end
	mouse.layoutConflict = layoutConflict

	local function presentConflict(id: string, message: string, conflict: Gestures.Conflict?)
		local v = views[id]
		if not v then
			return
		end

		if not v.conflict then
			v.conflict = ConflictView.new(v.root, mouse.scope, 40, function(mode)
				return mouse.resolve(id, mode)
			end)

			v.warning, v.swap, v.turnOff, v.cancel =
				v.conflict.warning, v.conflict.swap, v.conflict.turnOff, v.conflict.cancel
		end

		v.conflict.show(
			message,
			if conflict and not conflict.builtin then conflict.title else nil,
			if conflict and conflict.replacement then Gestures.label(conflict.replacement) else nil,
			conflict ~= nil and conflict.swappable,
			conflict ~= nil and conflict.canTurnOff
		)
	end

	local function choose(id: string, value: string): boolean
		if mouse.recorder then
			mouse.recorder.stop()
		end

		local proposed = table.clone(prefs.mouse)
		local ok, problem, conflict = Gestures.change(proposed, id, value)
		clearWarnings()

		if not ok then
			local v = views[id]
			if v then
				v.pending = value
				v.pendingBefore = Gestures.value(id, prefs.mouse)
				v.pendingOther = if conflict then conflict.id else nil
				v.pendingOtherBefore = if conflict and not conflict.builtin
					then Gestures.value(conflict.id, prefs.mouse)
					else nil

				presentConflict(id, problem or "Pick another gesture.", conflict)
			end

			redraw()
			return false
		end

		local saved = invoke("MouseGesture", { id = id, value = value })
		if not saved then
			presentConflict(id, "Gesture save is unconfirmed; try again.", nil)
		end

		mouse.render()
		redraw()
		return saved
	end
	mouse.choose = choose

	mouse.resolve = function(id: string, mode: string): boolean
		if mode == "Cancel" then
			clearWarnings()
			redraw()
			return true
		end

		local v = views[id]
		if not v or not v.pending then
			return false
		end

		local value = v.pending

		if mode ~= "Swap" and mode ~= "TurnOff" then
			return false
		end

		local conflict = Gestures.conflict(prefs.mouse, id, value)
		if conflict and conflict.builtin then
			return false
		end

		if
			not conflict
			or conflict.id ~= v.pendingOther
			or Gestures.value(id, prefs.mouse) ~= v.pendingBefore
			or Gestures.value(conflict.id, prefs.mouse) ~= v.pendingOtherBefore
		then
			choose(id, value)
			return false
		end

		if
			not conflict
			or (mode == "Swap" and not conflict.swappable)
			or (mode == "TurnOff" and not conflict.canTurnOff)
		then
			return false
		end

		if
			not invoke(
				if mode == "Swap" then "MouseGestureSwap" else "MouseGestureTurnOff",
				{ id = id, value = value }
			)
		then
			choose(id, value)
			return false
		end

		clearWarnings()
		mouse.render()
		redraw()

		return true
	end
end

return Conflicts
