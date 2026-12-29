--!strict
local Session = require(script.Parent.EditorSession)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Commands = require(script.Parent.Commands)

local Gesture = {}

export type Gesture = {
	keyId: string,
	move: (number) -> boolean,
	timeAt: (number) -> number?,
	finish: (boolean) -> (),
}

function Gesture.begin(
	s: Session.Session,
	keyId: string,
	duplicate: boolean,
	crossing: boolean,
	snapStep: number?,
	selection: { [string]: boolean }?
): Gesture?
	if s.ending then
		s:settle()
	end

	if not s:isEditable() or s.operation or not s:begin() then
		return nil
	end

	local token = if s.operation then s.operation.token else ""
	local epoch = s.epoch
	local newId = if duplicate then Store.id() else keyId
	local ids = if not duplicate and selection then table.clone(selection) else { [keyId] = true }
	local limit = if not duplicate
		then Commands.colorMove(s.document.source.channels.r, ids, crossing)
		else nil

	local done = false
	local function owns(): boolean
		return not done
			and not s.closed
			and s.epoch == epoch
			and s.operation ~= nil
			and s.operation.token == token
	end

	local function move(dt: number): boolean
		if not owns() then
			return false
		end

		return s:queueGesture(if duplicate
			then {
				kind = "Duplicate",
				keyId = keyId,
				newKeyId = newId,
				dt = dt,
				crossing = crossing,
				snapStep = if dt ~= 0 then snapStep else nil,
			}
			else {
				kind = "Move",
				keyId = keyId,
				ids = ids,
				dt = dt,
				dv = 0,
				crossing = crossing,
				snapStep = snapStep,
			})
	end

	if duplicate and not move(0) then
		s:cancel()
		return nil
	end

	s:select(if duplicate then { [newId] = true } else ids, newId)

	return {
		keyId = newId,
		move = move,

		timeAt = function(dt: number): number?
			return if limit then limit.time + Commands.colorDelta(limit, dt, snapStep) else nil
		end,

		finish = function(cancel: boolean)
			if owns() then
				if cancel then
					s:cancel()
				else
					s:commit()
				end
			end

			done = true
		end,
	}
end

return Gesture
