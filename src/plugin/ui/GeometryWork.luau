--!strict
local Geometry = require(script.Parent.GraphGeometry)

local Work = {}
Work.__index = Work

export type Work = typeof(setmetatable(
	{} :: {
		thread: thread?,
		result: Geometry.Result?,
		problem: string?,
		portions: number,
		maxPortionSeconds: number,
	},
	Work
))

function Work.new(factory: (() -> ()) -> Geometry.Result): Work
	return setmetatable({
		thread = coroutine.create(function()
			return factory(function()
				coroutine.yield()
			end)
		end),
		result = nil,
		problem = nil,
		portions = 0,
		maxPortionSeconds = 0,
	}, Work)
end

function Work.pending(self: Work): boolean
	return self.thread ~= nil
end

function Work.step(self: Work, seconds: number?): Geometry.Result?
	local active = self.thread
	if not active then
		return self.result
	end

	local start = os.clock()

	repeat
		local before = os.clock()
		local ok, value = coroutine.resume(active)
		self.portions += 1
		self.maxPortionSeconds = math.max(self.maxPortionSeconds, os.clock() - before)

		if not ok then
			self.problem, self.thread = tostring(value), nil
			return nil
		end

		if coroutine.status(active) == "dead" then
			self.result, self.thread = value, nil
			return self.result
		end
	until os.clock() - start >= (seconds or 0.0025)

	return nil
end

function Work.cancel(self: Work)
	local active = self.thread
	self.thread, self.result = nil, nil

	if active and coroutine.status(active) == "suspended" then
		coroutine.close(active)
	end
end

return Work
