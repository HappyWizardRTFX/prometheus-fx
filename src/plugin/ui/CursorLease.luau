--!strict
-- Hover and gesture owners share one PluginMouse property and one restore baseline.
local Cursor = {}
Cursor.icon = "rbxasset://SystemCursors/SizeEW"

export type Lease = {
	start: () -> boolean,
	stop: () -> (),
	status: () -> string,
	fork: (string) -> Lease,
	resting: (string?) -> (),
}

function Cursor.new(read: () -> string?, write: (string) -> (), requested: string?): Lease
	local active: {}? = nil
	local restingIcon: string? = nil
	local applied: string? = nil
	local previous: string? = nil
	local function claim(icon: string): boolean
		local ok, value = pcall(read)
		if not ok or value == nil then
			return false
		end

		local baseline = if applied and value == applied then previous else value

		if value ~= icon and not pcall(write, icon) then
			return false
		end

		applied, previous = icon, baseline
		return true
	end

	local function releaseTo(nextIcon: string?)
		if not applied then
			return
		end

		local ok, current = pcall(read)
		local restore = nextIcon or previous
		if ok and current == applied and restore ~= nil then
			if current == restore or pcall(write, restore) then
				applied = nextIcon

				if not nextIcon then
					previous = nil
				end

				return
			end
		end

		-- The engine or a different plugin has taken the cursor in the meantime.
		applied, previous = nil, nil
	end

	local function resting(icon: string?)
		if active or (restingIcon == nil and icon == nil) then
			restingIcon = icon
			return
		end

		restingIcon = icon

		-- Claiming again on every move takes the cursor back after Studio replaced it.
		-- It writes nothing while the icon is still ours.
		if icon then
			claim(icon)
		else
			releaseTo(nil)
		end
	end

	local function lease(icon: string): Lease
		local owner = {}
		local state = "Idle"

		return {
			start = function()
				if not claim(icon) then
					state = "Unavailable"
					return false
				end

				active = owner
				state = icon .. " requested; appearance needs native acceptance"
				return true
			end,

			stop = function()
				if active == owner then
					active = nil
					releaseTo(restingIcon)
				end

				state = "Idle"
			end,

			status = function()
				return state
			end,

			fork = lease,
			resting = resting,
		}
	end

	return lease(requested or Cursor.icon)
end

function Cursor.fromPlugin(pluginInstance: Plugin): (Lease, boolean)
	local mouse: PluginMouse? = nil
	pcall(function()
		mouse = pluginInstance:GetMouse()
	end)

	local lease = Cursor.new(function()
		return if mouse then mouse.Icon else nil
	end, function(icon)
		assert(mouse, "PluginMouse is unavailable")
		mouse.Icon = icon
	end)

	return lease, mouse ~= nil
end

return Cursor
