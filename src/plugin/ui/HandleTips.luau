--!strict
-- Approved raster masks decorate the existing hit frames; they never own input.
local Types = require(script.Parent.Parent.Shared.Types)
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Scope = require(script.Parent.Scope)
local Icons = require(script.Parent.Icons)

local Tips = {}

type Mount = (GuiObject, string, Color3, number) -> Frame
type State = { kind: string?, image: Frame?, angle: number }

function Tips.new(visuals: { Frame }, scope: Scope.Scope, mountPort: Mount?)
	local states: { State } = {}
	local mount = mountPort or Icons.mount
	local attempts, warned = 0, false

	for _ in visuals do
		table.insert(states, { kind = nil, image = nil, angle = 0 })
	end

	local function clear(state: State)
		if state.image then
			state.image:Destroy()
			state.image = nil
		end
	end

	scope:addCleanup(function()
		for _, state in states do
			clear(state)
		end
	end)

	return {
		render = function(index: number, key: Types.Key?, origin: Vector2, endpoint: Vector2, color: Color3)
			local state, visual = states[index], visuals[index]
			visual.BackgroundColor3 = color

			if not key then
				clear(state)
				state.kind = nil
				visual.BackgroundTransparency = 0

				return
			end

			local kind = (if key.tangent == "Broken" then "TipBroken" else "TipSmooth")
				.. (if key.weighted then "Tangents" else "")
			if kind ~= state.kind then
				clear(state)
				state.kind = kind
				attempts += 1

				local ok, image = pcall(mount, visual, kind, color, 20)
				if ok and not image:GetAttribute("PFXIconFallback") then
					state.image = image
				else
					local problem = if ok then image:GetAttribute("PFXIconFallback") else image

					if ok then
						image:Destroy()
					end

					if not warned then
						warn(
							"[PFX] Handle tip image unavailable. Using round handles. "
								.. ErrorText.clean(problem)
						)

						warned = true
					end
				end
			end

			local delta = endpoint - origin
			if delta.Magnitude >= 1 then
				state.angle = math.deg(math.atan2(delta.Y, delta.X))
			end

			local image = state.image
			visual.BackgroundTransparency = if image then 1 else 0

			if image then
				image.Rotation = state.angle
				Icons.color(image, color)
			end
		end,

		attempts = function()
			return attempts
		end,

		image = function(index: number)
			return states[index].image
		end,
	}
end

export type Controller = typeof(Tips.new({}, Scope.new()))

return Tips
