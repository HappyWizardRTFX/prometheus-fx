--!strict
-- Session-only input observation. This controller never changes wheel policy.
local Input = require(script.Parent.InputAdapter)
local WheelTypes = require(script.Parent.WheelTypes)
local Scope = require(script.Parent.Scope)
local RunService = game:GetService("RunService")

local Diagnostics = {}

export type Controller = WheelTypes.Observer

function Diagnostics.new(scope: Scope.Scope, sink: ((string) -> ())?): Controller
	local active, closed = false, false
	local frame, events, identities = 0, 0, 0
	local ids: { [InputObject]: number } = setmetatable({}, { __mode = "k" }) :: any
	local heartbeat: RBXScriptConnection? = nil

	local output: (string) -> () = sink or function(line: string)
		print(line)
	end

	local function set(value: boolean)
		if closed or active == value then
			return
		end

		active = value

		if heartbeat then
			heartbeat:Disconnect()
			heartbeat = nil
		end

		table.clear(ids)

		if active then
			frame, events, identities = 0, 0, 0
			heartbeat = RunService.Heartbeat:Connect(function()
				frame += 1
			end)
		end
	end

	scope:addCleanup(function()
		set(false)
		closed = true
	end)

	return {
		enabled = function()
			return active
		end,

		set = set,

		record = function(event: InputObject, surface: GuiObject, routed: boolean)
			if not active or closed or event.UserInputType ~= Enum.UserInputType.MouseWheel then
				return
			end

			local id = ids[event]
			if not id then
				identities += 1
				id = identities
				ids[event] = id
			end

			events += 1
			local position = Input.wheelPosition(event)

			-- Keep the requested tostring field. uid separately distinguishes real
			-- object identity without assuming its textual representation is unique.
			output(
				string.format(
					"[PFX wheel] frame=%d id=%s z=%.4f surface=%s routed=%s uid=%d x=%.2f y=%.2f",
					frame,
					tostring(event),
					Input.wheelDelta(event),
					surface:GetFullName(),
					tostring(routed),
					id,
					position.X,
					position.Y
				)
			)
		end,

		snapshot = function()
			return { enabled = active, frame = frame, events = events, identities = identities }
		end,
	}
end

return Diagnostics
