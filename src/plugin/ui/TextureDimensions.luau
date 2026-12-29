--!strict
local Scope = require(script.Parent.Scope)
local Geometry = require(script.Parent.TextureGeometry)
local LifeTexture = require(script.Parent.LifeTexture)

local Dimensions = {}

export type Port = { read: (Content) -> Vector2?, after: (number, () -> ()) -> () -> () }

local default: Port = {
	read = function(content)
		local image = game:GetService("AssetService"):CreateEditableImageAsync(content)

		if not image then
			return nil
		end

		local ok, size = pcall(function()
			return image.Size
		end)

		image:Destroy()
		return if ok then size else nil
	end,

	after = LifeTexture.defaultPort.after,
}

type Job = { key: any, settled: boolean, thread: thread?, cancelTimer: (() -> ())? }

function Dimensions.new(scope: Scope.Scope, changed: (Vector2?) -> (), valid: () -> boolean, supplied: Port?)
	local port = supplied or default
	local key: any = nil
	local value: Vector2? = nil
	local active, closed, attempted = false, false, false
	local cancelFailures = 0
	local state = "Idle"
	local pending: Job? = nil
	local uriSizes: { [string]: Vector2 } = {}
	local uriOrder: { string } = {}

	local function cached(source: Content?): Vector2?
		local uri = if source then source.Uri else nil
		return if uri then uriSizes[uri] else nil
	end

	local function current(): boolean
		local ok, allowed = pcall(valid)
		return ok and allowed == true and active and not closed and not scope.destroyed
	end

	local function cancel(job: Job)
		job.settled = true
		if pending == job then
			pending = nil
		end

		local timer, worker = job.cancelTimer, job.thread
		job.cancelTimer, job.thread = nil, nil

		if timer and not pcall(timer) then
			cancelFailures += 1
		end

		if worker and worker ~= coroutine.running() then
			pcall(task.cancel, worker)
		end
	end

	local function pause()
		active = false

		if pending then
			cancel(pending)
			attempted = false
		end

		if not closed then
			state = "Suspended"
		end
	end

	local function close()
		if closed then
			return
		end

		pause()
		closed, key, value, state = true, nil, nil, "Closed"
	end

	scope:addCleanup(close)

	return {
		cached = cached,

		set = function(nextKey: any, source: Content?, known: Vector2?, enabled: boolean)
			if closed or scope.destroyed then
				return
			end

			if key ~= nextKey then
				if pending then
					cancel(pending)
				end

				key, value, attempted, state = nextKey, nil, false, "Idle"
			end

			active = enabled

			if not enabled then
				pause()
				return
			end

			if not current() then
				pause()
				return
			elseif key ~= nextKey then
				return
			end

			known = known or cached(source)
			if Geometry.validSize(known) then
				if pending then
					cancel(pending)
				end

				attempted, state = true, "Known"

				if value ~= known then
					value = known
					changed(value)
				end

				return
			elseif value then
				state = "Known"
				return
			elseif pending then
				return
			elseif attempted then
				state = "Unknown"
				return
			end

			attempted = true

			if not source or source.SourceType == Enum.ContentSourceType.None then
				state = "Unknown"
				return
			end

			if source.SourceType == Enum.ContentSourceType.Object then
				local object = source.Object
				local ok, size = pcall(function()
					return if object and object:IsA("EditableImage")
						then (object :: EditableImage).Size
						else nil
				end)

				state = "Unknown"

				if ok and Geometry.validSize(size) then
					value, state = size, "Known"
					changed(value)
				end

				return
			end

			local job: Job = { key = key, settled = false }
			pending, state = job, "Loading"

			local function complete(size: Vector2?)
				if pending ~= job or job.settled or job.key ~= key then
					return
				end

				cancel(job)
				local allowed = current()

				if job.key ~= key or pending then
					return
				elseif not allowed then
					attempted, state = false, "Suspended"
					return
				end

				value = if Geometry.validSize(size) then size else nil
				state = if value then "Known" else "Unknown"
				local uri = if source then source.Uri else nil
				if uri and value and not uriSizes[uri] then
					if #uriOrder == 64 then
						uriSizes[table.remove(uriOrder, 1) :: string] = nil
					end

					table.insert(uriOrder, uri)
					uriSizes[uri] = value
				end

				changed(value)
			end

			local timed, stop = pcall(port.after, 5, function()
				complete(nil)
			end)
			if not timed then
				complete(nil)
				return
			elseif job.settled then
				if not pcall(stop) then
					cancelFailures += 1
				end

				return
			end

			job.cancelTimer = stop
			job.thread = task.defer(function()
				if not current() or pending ~= job then
					complete(nil)
					return
				end

				local ok, size = pcall(port.read, source :: Content)
				complete(if ok then size else nil)
			end)
		end,

		pause = pause,
		close = close,

		value = function(): Vector2?
			return value
		end,

		stats = function()
			return {
				state = state,
				cancelFailures = cancelFailures,
				jobs = if pending then 1 else 0,
				timers = if pending and pending.cancelTimer then 1 else 0,
			}
		end,
	}
end

return Dimensions
