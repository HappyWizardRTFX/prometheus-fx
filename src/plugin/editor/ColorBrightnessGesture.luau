--!strict
local Session = require(script.Parent.EditorSession)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local ColorMath = require(script.Parent.ColorMath)
local Chroma = require(script.Parent.ColorChroma)

local Gesture = {}

export type Gesture = { move: (number, number) -> boolean, finish: (boolean) -> () }

function Gesture.begin(session: Session.Session, keyId: string): Gesture?
	if session.ending then
		session:settle()
	end

	if not session:isEditable() or session.operation or session.document.source.kind ~= "ColorGradient" then
		return nil
	end

	local index: number? = nil

	for i, key in session.document.source.channels.r.keys do
		if key.id == keyId then
			index = i
			break
		end
	end

	if not index then
		return nil
	end

	local point = Gradient.at(session.document.source, index)
	local hue, saturation, lightness =
		Chroma.resolve(keyId, Color3.new(point.r, point.g, point.b), session.document.id)

	if not session:begin() then
		return nil
	end

	local token = if session.operation then session.operation.token else ""
	local epoch, revision = session.epoch, session.revision
	local done, previous, remainder = false, 0, 0

	local function recording(): boolean
		return not done
			and not session.closed
			and session.epoch == epoch
			and session.operation ~= nil
			and session.operation.token == token
	end

	return {
		move = function(deltaY, step)
			if
				not recording()
				or session.activeId ~= keyId
				or session.revision ~= revision
				or deltaY ~= deltaY
				or math.abs(deltaY) == math.huge
				or step <= 0
				or step ~= step
				or step == math.huge
			then
				return false
			end

			remainder += previous - deltaY
			previous = deltaY

			-- Two logical pixels per step reach pure black or white in one stroke.
			local ticks = if remainder >= 0 then math.floor(remainder / 2) else math.ceil(remainder / 2)
			remainder -= ticks * 2
			local nextValue = math.clamp(lightness + ticks * step, 0, 1)
			if nextValue == lightness then
				return true
			end

			local color = ColorMath.fromHSL(hue, saturation, nextValue)
			local applied = session:queueGesture({
				kind = "Edit",
				keyId = keyId,
				color = { r = color.R, g = color.G, b = color.B },
			})
			if applied then
				lightness, revision = nextValue, session.revision
			end

			return applied
		end,

		finish = function(cancel)
			if recording() then
				if cancel or session.revision ~= revision then
					session:cancel()
				else
					session:commit()
				end
			end

			done = true
		end,
	}
end

return Gesture
