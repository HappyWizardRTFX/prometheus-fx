--!strict
local ContentProvider = game:GetService("ContentProvider")
local Scope = require(script.Parent.Scope)
local Tokens = require(script.Parent.DesignTokens)

local Texture = {}

export type Port = {
	preload: (string, (Enum.AssetFetchStatus) -> ()) -> () -> (),
	after: (number, () -> ()) -> () -> (),
}

local default: Port = {
	preload = function(address, completed)
		local probe = Instance.new("ImageLabel")
		probe.Image = address
		local active = true
		local thread = task.spawn(function()
			local status = Enum.AssetFetchStatus.Failure
			local ok = pcall(function()
				ContentProvider:PreloadAsync({ probe }, function(_, fetched)
					status = fetched
				end)
			end)

			if active then
				active = false
				probe:Destroy()
				completed(if ok then status else Enum.AssetFetchStatus.Failure)
			end
		end)

		return function()
			if active then
				active = false
				probe:Destroy()
				pcall(task.cancel, thread)
			end
		end
	end,

	after = function(seconds, work)
		local thread = task.delay(seconds, work)
		return function()
			pcall(task.cancel, thread)
		end
	end,
}

Texture.defaultPort = table.freeze(default)

function Texture.new(image: ImageLabel, scope: Scope.Scope, changed: () -> (), injected: Port?)
	local port = injected or default
	local state, address, columns = "Off", "", 1
	local generation = 0
	local stopPreload: (() -> ())? = nil
	local stopTimeout: (() -> ())? = nil
	local function clear()
		generation += 1

		if stopPreload then
			stopPreload()
			stopPreload = nil
		end

		if stopTimeout then
			stopTimeout()
			stopTimeout = nil
		end
	end

	scope:addCleanup(clear)

	return {
		set = function(nextAddress: string, nextColumns: number?)
			if scope.destroyed then
				return
			end

			local count = nextColumns or 0
			if address == nextAddress and columns == count then
				return
			end

			clear()
			address, columns = nextAddress, count
			image.Image = ""

			if address == "" then
				state = "Off"
			elseif
				count ~= 1 and count ~= 2 and count ~= 4 and count ~= 8
				or string.find(string.lower(address), "rbxtemp", 1, true)
			then
				state = "Fallback"
			else
				state = "Loading"
				image.Image = address
				local epoch = generation
				local function completed(status: Enum.AssetFetchStatus)
					if scope.destroyed or epoch ~= generation then
						return
					end

					local nextState = if status == Enum.AssetFetchStatus.Success then "Loaded" else "Fallback"

					if stopTimeout then
						stopTimeout()
						stopTimeout = nil
					end

					if nextState ~= state then
						state = nextState
						changed()
					end
				end

				stopTimeout = port.after(Tokens.timing.textureLoadTimeout, function()
					if scope.destroyed or epoch ~= generation then
						return
					end

					stopTimeout = nil

					if state == "Loading" then
						state = "Fallback"
						changed()
					end
				end)

				local ok, cancel = pcall(port.preload, address, completed)
				if ok then
					stopPreload = cancel
				else
					completed(Enum.AssetFetchStatus.Failure)
				end
			end

			changed()
		end,

		state = function()
			return state
		end,
	}
end

return Texture
