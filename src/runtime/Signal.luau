--!strict
-- A one-shot completion signal. Subscribers are released before callbacks run.
local Signal = {}
Signal.__index = Signal

export type Connection = { Connected: boolean, Disconnect: (self: Connection) -> () }
type Listener = { connection: Connection, callback: (() -> ())?, disconnect: (Connection) -> () }
export type Signal = typeof(setmetatable({} :: { fired: boolean, listeners: { Listener } }, Signal))

function Signal.new(): Signal
	return setmetatable({ fired = false, listeners = {} }, Signal)
end

function Signal.Connect(self: Signal, callback: () -> ()): Connection
	local owner: Signal? = if self.fired then nil else self
	local listener: Listener
	local connection: Connection = {
		Connected = owner ~= nil,

		Disconnect = function(c)
			c.Connected = false
			listener.callback = nil
			local active = owner

			owner = nil

			-- Fire owns a detached list. An earlier callback can still cancel
			-- a later callback by clearing it without changing traversal order.
			if active and not active.fired then
				local index = table.find(active.listeners, listener)
				if index then
					table.remove(active.listeners, index)
				end
			end
		end,
	}

	listener = {
		connection = connection,
		callback = if owner then callback else nil,
		disconnect = connection.Disconnect,
	}

	if owner then
		table.insert(owner.listeners, listener)
	end

	return connection
end

Signal.Once = Signal.Connect

function Signal.Wait(self: Signal)
	if self.fired then
		return
	end

	local thread = coroutine.running()
	self:Connect(function()
		task.spawn(thread)
	end)

	coroutine.yield()
end

function Signal.Fire(self: Signal)
	if self.fired then
		return
	end

	self.fired = true
	local listeners = self.listeners
	self.listeners = {}

	for _, listener in listeners do
		local callback = listener.callback
		listener.disconnect(listener.connection)

		if callback then
			-- Start immediately, but let a yielding subscriber suspend its own thread.
			-- It must not hold Player's pending-notification traversal open.
			task.spawn(function()
				local ok, message = pcall(function()
					callback()
					return ""
				end)
				if not ok then
					warn("PFX completion callback failed: " .. tostring(message))
				end
			end)
		end
	end
end

return Signal
