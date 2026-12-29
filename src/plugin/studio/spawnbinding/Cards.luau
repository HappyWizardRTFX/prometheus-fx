--!strict
-- Adds and deletes streams and bursts.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.SpawnModel)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Cards = {}

function Cards.addStream(self: Contract.Binding): boolean
	self:refresh()

	if not self.target or not self.config or self.readOnly then
		return false
	end

	if self.config.stream then
		-- P499: with Stream 1 present, add Stream 2..8 beside it.
		if Model.streamCount(self.config) >= Schema.maxStreams then
			if self:groupEditing() then
				return self:_configure(
					self.config,
					"Add stream",
					nil,
					nil,
					nil,
					{ kind = "AddStream", index = Schema.maxStreams + 1 }
				)
			end

			self.message = "Eight streams maximum."
			self:emit()
			return false
		end

		local c = Schema.copyV2(self.config)
		local more = c.moreStreams or {}
		table.insert(more, Model.newStream({ kind = "Fixed" :: "Fixed", a = 10 }))
		c.moreStreams = more

		local ids = Helpers.cloneIds(self.ids)
		ids.more = ids.more or {}
		table.insert(assert(ids.more, "Missing stream ids"), self.identity.fresh())

		local added =
			self:_configure(c, "Add stream", nil, ids, nil, { kind = "AddStream", index = #more + 1 })
		if added then
			self:selectTrack("stream" .. (#more + 1), true)
		end

		return added
	end

	local saved = self.memory.get(self.target)
	local rate = if saved.stream
		then saved.stream.rate
		else { kind = "Fixed" :: "Fixed", a = if self.nativeRate > 0 then self.nativeRate else 10 }

	local c = Schema.copyV2(self.config)
	c.stream = Model.newStream(rate)
	local ids = Helpers.cloneIds(self.ids)
	ids.stream = self.identity.fresh()
	local result = self:_configure(c, "Add stream", nil, ids, nil, { kind = "Stream" })
	if result then
		self:selectTrack("stream", true)
	end

	return result
end

function Cards.deleteStream(self: Contract.Binding, track: string?): boolean
	self:refresh()
	local n = Model.streamNumber(track or "stream")
	if n and n >= 2 then
		local config = self.config
		if self.readOnly or not config or not config.moreStreams or not config.moreStreams[n - 1] then
			return false
		end

		local c = Schema.copyV2(config)
		local more = assert(c.moreStreams, "Missing extra streams")
		table.remove(more, n - 1)
		c.moreStreams = if #more > 0 then more else nil

		local ids = Helpers.cloneIds(self.ids)
		if ids.more then
			table.remove(ids.more, n - 1)

			if #ids.more == 0 then
				ids.more = nil
			end
		end

		return self:_configure(c, "Delete stream", nil, ids, nil, { kind = "DeleteStream", index = n })
	end

	local e = self.target
	if not e or not self.config or not self.config.stream or self.readOnly then
		return false
	end

	local saved = self.memory.get(e)
	local memory: Model.Memory = {
		stream = Model.streamCopy(self.config.stream),
		moreStreams = saved.moreStreams,
		bursts = saved.bursts,
	}

	local oldIds = Helpers.cloneIds(self.ids)
	local c = Schema.copyV2(self.config)
	c.stream = nil

	local ids = Helpers.cloneIds(self.ids)
	ids.stream = nil

	if c.moreStreams and #c.moreStreams > 0 then
		-- Stream 2 becomes Stream 1 and keeps its identity.
		c.stream = table.remove(c.moreStreams, 1)
		ids.stream = if ids.more then table.remove(ids.more, 1) else self.identity.fresh()

		if #c.moreStreams == 0 then
			c.moreStreams = nil
		end

		if ids.more and #ids.more == 0 then
			ids.more = nil
		end
	end

	local extra: Contract.Values? = if self.snapshot[Timings.repeatMatchKey] ~= nil
		then { [Timings.repeatMatchKey] = false }
		else nil
	local result = self:_configure(c, "Delete stream", extra, ids, nil, { kind = "DeleteStream", index = 1 })
	if result then
		self.memory.set(e, memory)
		self.rememberedIds[e] = oldIds
	end

	return result
end

function Cards.addBurst(self: Contract.Binding): boolean
	self:refresh()

	if not self.config or self.readOnly then
		return false
	end

	if #self.config.bursts >= 8 then
		if self:groupEditing() then
			return self:_configure(self.config, "Add burst", nil, nil, nil, { kind = "AddBurst", index = 9 })
		end

		self.message = "Eight bursts maximum."
		self:emit()
		return false
	end

	local c = Schema.copyV2(self.config)
	table.insert(c.bursts, Model.newBurst())
	local ids = Helpers.cloneIds(self.ids)
	table.insert(ids.bursts, self.identity.fresh())

	local result = self:_configure(c, "Add burst", nil, ids, nil, { kind = "AddBurst", index = #c.bursts })
	if result then
		self:selectTrack(#c.bursts, true)
	end

	return result
end

function Cards.deleteBurst(self: Contract.Binding, index: number): boolean
	self:refresh()

	if not self.config or self.readOnly or index % 1 ~= 0 or not self.config.bursts[index] then
		return false
	end

	local c = Schema.copyV2(self.config)
	table.remove(c.bursts, index)
	local ids = Helpers.cloneIds(self.ids)
	table.remove(ids.bursts, index)

	return self:_configure(c, "Delete burst", nil, ids, nil, { kind = "DeleteBurst", index = index })
end

function Cards.chooseCard(self: Contract.Binding, card: Model.Card): boolean
	self:refresh()
	local e = self.target
	if not e or not self.config or self.readOnly then
		return false
	end

	if Model.card(self.config) == card then
		if self.options.group and self.options.group() and not self.recovery then
			return self:_configure(self.config, "Choose " .. card, nil, nil, nil, { kind = "Card" })
		end

		return if self.recovery
			then self:_configure(self.config, "Repair spawn settings", nil, nil, true)
			else true
	end

	local c, ids, remember = Helpers.cardConfig(self, e, card)
	local result = self:_configure(c, "Choose " .. card, nil, ids, nil, { kind = "Card" })
	if result then
		remember()
	end

	return result
end

return Cards
