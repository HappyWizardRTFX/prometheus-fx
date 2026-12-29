--!strict
-- Does the work of one frame.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Advancing = {}

function Advancing._completed(self: Contract.Session)
	if not Helpers.elapsed(self) then
		self:_fail("The preview clock is unavailable.")
		return
	end

	local request, canReplay, remaining = self.request, self.replay and not self.forever, self.remaining
	local continuing = canReplay and request ~= nil and Helpers.current(request)
	local generation = self:_release(continuing)
	if self.closed or self.generation ~= generation then
		return
	end

	if continuing and request and Helpers.current(request) then
		local time = Helpers.now(self)
		if not time then
			self:_fail("The preview clock is unavailable.")
			return
		end

		self.request, self.remaining, self.state, self.gapAt = request, remaining, "ReplayGap", time + 0.5
	else
		Helpers.releaseRetained(self)
		self.request, self.remaining, self.state, self.replay = nil, {}, "Ready", false
	end

	Helpers.notify(self)
end

function Advancing._advance(self: Contract.Session, dt: number)
	if self.closed then
		return
	end

	if type(dt) ~= "number" or dt ~= dt or dt < 0 or dt == math.huge then
		self:_fail("The preview update interval is invalid.")
		return
	end

	local request = self.request
	if request and not Helpers.current(request) then
		self:stop()
		return
	end

	if self.state == "Preparing" then
		self:_prepare()
		return
	end

	if self.state == "ReplayGap" then
		local time = Helpers.now(self)
		if not time then
			self:_fail("The preview clock is unavailable.")
			return
		end

		if self.replay and self.gapAt and time >= self.gapAt and request then
			local members, audible = {}, false
			for _, source in request.members do
				if self.remaining[source] and Helpers.valid(request, source) then
					table.insert(members, source)
					audible = audible or not Helpers.waitsForSolo(self, request, source)
				end
			end

			if #members == 0 then
				self:_fail("No emitters can be previewed.")
				return
			end

			if not audible then
				self.gapAt = time + 0.5
				return
			end

			self:_begin(request, members, false)
		end

		return
	end

	local player, handle = self.player, self.handle
	if not player or not handle then
		return
	end

	local generation = self.generation

	-- Deferred AncestryChanged may arrive after this engine update. Membership
	-- must be valid before any further event, independently of signal delivery.
	if request then
		for _, member in self.members do
			-- Roblox emission replaces an in-memory native stream at once.
			if
				not member.retired
				and (not Helpers.valid(request, member.source) or (member.native and member.source.Enabled))
			then
				self:_drop(member, generation)
			end

			if self.closed or self.generation ~= generation then
				return
			end
		end
	end

	if not Helpers.elapsed(self) then
		self:_fail("The preview clock is unavailable.")
		return
	end

	if player.lastFailure ~= "" then
		self.message, self.replay = player.lastFailure, false
	end

	if handle.finished.fired then
		self:_completed()
		return
	end

	local ok, problem = pcall(function()
		player:step(dt)
		return true
	end)
	if not ok then
		self:_fail("Preview update failed: " .. ErrorText.clean(problem))
		return
	end

	if self.closed or self.generation ~= generation then
		return
	end

	if self.emissionFailure then
		self:_fail("Preview emission failed: " .. self.emissionFailure)
		return
	end

	if player.lastFailure ~= "" then
		self.message, self.replay = player.lastFailure, false
	end

	if handle.finished.fired then
		self:_completed()
		return
	end

	self.state = if handle.emissionFinished.fired then "Draining" else "Active"
	local notice = math.floor(self.elapsed * 10)
	if notice ~= self.lastNotice then
		self.lastNotice = notice
		Helpers.notify(self)
	end
end

function Advancing.update(self: Contract.Session, dt: number)
	if self.closed or self.updating then
		return
	end

	self.updating = true
	local generation = self.generation

	local ok, problem = pcall(function()
		self:_advance(dt)
		return true
	end)

	self.updating = false
	if not ok and not self.closed and self.generation == generation then
		self:_fail("Preview update could not complete: " .. ErrorText.clean(problem))
	end
end

return Advancing
