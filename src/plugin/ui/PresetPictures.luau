--!strict
local Scope = require(script.Parent.Scope)
local LifeTexture = require(script.Parent.LifeTexture)
local Tokens = require(script.Parent.DesignTokens)

local Pictures = {}
Pictures.__index = Pictures

type Entry = {
	image: ImageLabel,
	id: string,
	uri: string,
	tint: Color3,
	epoch: number,
	valid: () -> boolean,
	state: string,
}

type Request = {
	uri: string,
	serial: number,
	listeners: { [ImageLabel]: Entry },
	settled: boolean,
	cancelTimer: (() -> ())?,
	cancelLoad: (() -> ())?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		port: LifeTexture.Port,
		closed: boolean,
		clearing: boolean,
		serial: number,
		entries: { [ImageLabel]: Entry },
		requests: { [string]: Request },
		cache: { [string]: string },
		order: { string },
		changed: ((ImageLabel, string) -> ())?,
		cancelFailures: number,
	},
	Pictures
))

local function cancel(self: Controller, request: Request)
	local timer, load = request.cancelTimer, request.cancelLoad
	request.cancelTimer, request.cancelLoad = nil, nil

	for _, stop in { timer, load } do
		if stop and not pcall(stop) then
			self.cancelFailures += 1
		end
	end
end

local function valid(self: Controller, entry: Entry): boolean
	if self.closed or self.clearing or self.entries[entry.image] ~= entry or entry.image.Parent == nil then
		return false
	end

	local ok, current = pcall(entry.valid)

	return ok
		and current == true
		and not self.closed
		and not self.clearing
		and self.entries[entry.image] == entry
		and entry.image.Parent ~= nil
end

local function display(self: Controller, entry: Entry, state: string)
	if not valid(self, entry) then
		return
	end

	local painted, current = pcall(function()
		local image = entry.image

		if state == "Loaded" then
			if image.Image ~= entry.uri then
				image.Image = entry.uri

				if not valid(self, entry) then
					return false
				end
			end

			if image.ImageColor3 ~= entry.tint then
				image:SetAttribute("PFXUserColor", true)
				image.ImageColor3 = entry.tint

				if not valid(self, entry) then
					return false
				end
			end

			image.Visible = true
		else
			image.Image = ""

			if not valid(self, entry) then
				return false
			end

			image.Visible = false
		end

		return true
	end)

	if not valid(self, entry) or (painted and not current) then
		return
	end

	local nextState = if painted then state else "Fallback"
	if entry.state ~= nextState then
		entry.state = nextState

		if self.changed then
			self.changed(entry.image, nextState)
		end
	end
end

local function remember(self: Controller, uri: string, state: string)
	local index = table.find(self.order, uri)
	if index then
		table.remove(self.order, index)
	end

	self.cache[uri] = state
	table.insert(self.order, uri)

	while #self.order > 32 do
		local evicted = table.remove(self.order, 1)
		if evicted then
			self.cache[evicted] = nil
		end
	end
end

local function complete(self: Controller, request: Request, status: Enum.AssetFetchStatus)
	if
		self.closed
		or self.clearing
		or request.serial ~= self.serial
		or request.settled
		or self.requests[request.uri] ~= request
	then
		return
	end

	request.settled = true
	self.requests[request.uri] = nil
	cancel(self, request)

	if self.closed or self.clearing or request.serial ~= self.serial then
		table.clear(request.listeners)
		return
	end

	local state = if status == Enum.AssetFetchStatus.Success then "Loaded" else "Fallback"
	remember(self, request.uri, state)

	for image, entry in request.listeners do
		if valid(self, entry) and entry.uri == request.uri then
			display(self, entry, state)
		elseif self.entries[image] == entry then
			self.entries[image] = nil
		end
	end

	table.clear(request.listeners)
end

local function start(self: Controller, request: Request)
	local timed, stopTimer = pcall(self.port.after, Tokens.timing.textureLoadTimeout, function()
		complete(self, request, Enum.AssetFetchStatus.Failure)
	end)
	if not timed then
		complete(self, request, Enum.AssetFetchStatus.Failure)
		return
	end

	if request.settled then
		pcall(stopTimer)
		return
	end

	request.cancelTimer = stopTimer
	local live = false

	if
		not self.closed
		and not self.clearing
		and request.serial == self.serial
		and self.requests[request.uri] == request
	then
		for _, entry in request.listeners do
			if valid(self, entry) then
				live = true
				break
			end
		end
	end

	if not live then
		request.settled = true
		if self.requests[request.uri] == request then
			self.requests[request.uri] = nil
		end

		cancel(self, request)

		for image, entry in request.listeners do
			if self.entries[image] == entry then
				self.entries[image] = nil
			end
		end

		table.clear(request.listeners)
		return
	end

	local loaded, stopLoad = pcall(self.port.preload, request.uri, function(status)
		complete(self, request, status)
	end)
	if not loaded then
		complete(self, request, Enum.AssetFetchStatus.Failure)
	elseif request.settled then
		pcall(stopLoad)
	else
		request.cancelLoad = stopLoad
	end
end

function Pictures.new(
	scope: Scope.Scope,
	changed: ((ImageLabel, string) -> ())?,
	port: LifeTexture.Port?
): Controller
	local self: Controller = setmetatable({
		port = port or LifeTexture.defaultPort,
		closed = false,
		clearing = false,
		serial = 0,
		entries = {},
		requests = {},
		cache = {},
		order = {},
		changed = changed,
		cancelFailures = 0,
	}, Pictures)

	scope:addCleanup(function()
		self:close()
	end)

	return self
end

function Pictures.remove(self: Controller, image: ImageLabel)
	local entry = self.entries[image]
	if not entry then
		return
	end

	self.entries[image] = nil
	local request = self.requests[entry.uri]
	if request and request.listeners[image] == entry then
		request.listeners[image] = nil

		if next(request.listeners) == nil then
			request.settled = true
			self.requests[entry.uri] = nil
			cancel(self, request)
		end
	end

	if self.entries[image] == nil then
		pcall(function()
			image.Image, image.Visible = "", false
		end)
	end
end

function Pictures.set(
	self: Controller,
	image: ImageLabel,
	id: string,
	uri: string,
	tint: Color3,
	epoch: number,
	current: () -> boolean
)
	if self.closed or self.clearing then
		return
	end

	local serial = self.serial
	local permitted, visible = pcall(current)

	if self.closed or self.clearing or self.serial ~= serial then
		return
	end

	if not permitted or not visible or image.Parent == nil then
		self:remove(image)
		return
	end

	local prior = self.entries[image]
	if prior and prior.id == id and prior.uri == uri and prior.epoch == epoch then
		prior.tint, prior.valid = tint, current
		if prior.state == "Loaded" then
			display(self, prior, "Loaded")
		end

		return
	end

	self:remove(image)

	local entry: Entry =
		{ image = image, id = id, uri = uri, tint = tint, epoch = epoch, valid = current, state = "Off" }
	self.entries[image] = entry

	if uri == "" then
		display(self, entry, "Fallback")
		return
	end

	local cached = self.cache[uri]
	if cached then
		remember(self, uri, cached)
		display(self, entry, cached)
		return
	end

	display(self, entry, "Loading")

	if not valid(self, entry) then
		if self.entries[image] == entry then
			self.entries[image] = nil
		end

		return
	end

	local request = self.requests[uri]
	if request then
		request.listeners[image] = entry
	else
		local fresh: Request =
			{ uri = uri, serial = self.serial, settled = false, listeners = { [image] = entry } }
		self.requests[uri] = fresh
		start(self, fresh)
	end
end

function Pictures.state(self: Controller, image: ImageLabel): string
	local entry = self.entries[image]
	return if entry then entry.state else "Off"
end

function Pictures.clear(self: Controller)
	if self.clearing then
		return
	end

	self.clearing = true
	self.serial += 1
	local images = {}

	for image in self.entries do
		table.insert(images, image)
	end

	for _, image in images do
		self:remove(image)
	end

	for uri, request in self.requests do
		request.settled = true
		self.requests[uri] = nil
		cancel(self, request)
		table.clear(request.listeners)
	end

	table.clear(self.entries)
	table.clear(self.cache)
	table.clear(self.order)
	self.clearing = false
end

function Pictures.stats(self: Controller): {
	entries: number,
	requests: number,
	timers: number,
	tasks: number,
	cache: number,
	cancelFailures: number,
}
	local entries, requests, timers, tasks, cached = 0, 0, 0, 0, 0
	for _ in self.entries do
		entries += 1
	end

	for _, request in self.requests do
		requests += 1

		if request.cancelTimer then
			timers += 1
		end

		if request.cancelLoad then
			tasks += 1
		end
	end

	for _ in self.cache do
		cached += 1
	end

	return {
		entries = entries,
		requests = requests,
		timers = timers,
		tasks = tasks,
		cache = cached,
		cancelFailures = self.cancelFailures,
	}
end

function Pictures.close(self: Controller)
	if self.closed then
		return
	end

	self.closed = true
	self:clear()
end

return Pictures
