--!strict
-- Runs the actions of Quick Favorites.
local BatchEdit = require(script.Parent.Parent.BatchEdit)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Model = require(script.Parent.Parent.SpawnModel)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local GroupEmitterEdit = require(script.Parent.Parent.GroupEmitterEdit)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)
local Fields = require(script.Parent.Fields)

local Favorites = {}

function Favorites.runGroupFavorite(self: Contract.Binding, id: string, value: string?): boolean
	if id == "Emitter.Mode" and (value == "Stream" or value == "Burst" or value == "Both") then
		return self:chooseCard(value)
	elseif id == "Emitter.WhenDone" and value then
		return self:setWhenDone(value)
	elseif id == "Emitter.AddBurst" then
		return self:addBurst()
	elseif id == "Emitter.Track.Stream.Timing" and value then
		return self:setMode("stream", value)
	elseif id == "Emitter.Track.Stream.ValueMode" and self.config and self.config.stream then
		return self:setValue("stream", "rate", Model.cycleValue(self.config.stream.rate, false))
	end

	return false
end

function Favorites.favoriteCurrent(
	self: Contract.Binding,
	emitter: ParticleEmitter,
	id: string
): (any, string?)
	local source = Helpers.favoriteSource(self, emitter)
	local config = source.config
	if not config or source.readOnly or source.recovery then
		return nil, "The selected emitter is read-only."
	end

	if id == "Emitter.Mode" then
		return Model.card(config) or false, nil
	elseif id == "Emitter.WhenDone" then
		return config.onFinish, nil
	elseif id == "Emitter.AddBurst" then
		if #config.bursts >= 8 then
			return nil, "Eight bursts maximum."
		end

		return true, nil
	elseif config.stream then
		return if id == "Emitter.Track.Stream.Timing" then config.stream.mode else config.stream.rate.kind,
			nil
	end

	return nil, "The selected emitter has no editable Stream."
end

function Favorites.prepareFavorite(
	self: Contract.Binding,
	emitter: ParticleEmitter,
	id: string,
	value: string?
): (BatchEdit.Plan?, string?)
	local source = Helpers.favoriteSource(self, emitter)
	if not source.config or source.readOnly or source.recovery then
		return nil, "The selected emitter is read-only."
	end

	local config = Schema.copyV2(source.config)
	local ids, remember = Helpers.cloneIds(source.ids), nil

	if id == "Emitter.Mode" then
		if value ~= "Stream" and value ~= "Burst" and value ~= "Both" then
			return nil, "Choose an Emitter mode."
		end

		if Model.card(config) ~= value then
			config, ids, remember = Helpers.cardConfig(source, emitter, value :: Model.Card)
		end
	elseif id == "Emitter.WhenDone" then
		if value ~= "Complete" and value ~= "Kill" then
			return nil, "Choose what happens when the effect ends."
		end

		config = Helpers.whenDone(source, value)
	elseif id == "Emitter.AddBurst" then
		if #config.bursts >= 8 then
			return nil, "Eight bursts maximum."
		end

		table.insert(config.bursts, Model.newBurst())
		table.insert(ids.bursts, source.identity.fresh())
	else
		local stream = config.stream
		if not stream then
			return nil, "The selected emitter has no editable Stream."
		end

		if
			id == "Emitter.Track.Stream.Timing"
			and (value == "Forever" or value == "Once" or value == "Repeat")
		then
			stream.mode = value
		elseif id == "Emitter.Track.Stream.ValueMode" then
			stream.rate = Model.cycleValue(stream.rate, false)
		else
			return nil, "The Stream option is unavailable."
		end
	end

	local prepared, okay = Helpers.prepareConfiguration(source, config)
	if not okay then
		return nil, if source.message ~= "" then source.message else "Emitter settings could not be prepared."
	end

	local expected, parent = source.snapshot, emitter.Parent
	local write: (ParticleEmitter, string, any) -> () = source.options.write or Fields.writeField
	local fields: { BatchEdit.Field } = {}

	if prepared then
		for _, key in Helpers.keys do
			if expected[key] ~= prepared.desired[key] then
				table.insert(fields, {
					before = expected[key],
					after = prepared.desired[key],

					read = function()
						return Fields.readField(emitter, key)
					end,

					write = function(nextValue)
						write(emitter, key, nextValue)
					end,
				})
			end
		end
	end

	return {
		fields = fields,

		guard = function()
			return emitter.Parent == parent and emitter:IsDescendantOf(game) and not Temporary.is(emitter)
		end,

		verify = function()
			if prepared then
				Helpers.verifyConfiguration(emitter, prepared.desired)
			end
		end,

		committed = function()
			if #fields == 0 or not prepared then
				return
			end

			local nextConfig = prepared.config
			self.identity.remember(emitter, nextConfig, ids)

			if prepared.desired["@Native"] and nextConfig.stream then
				self.nativeStreams[emitter] = Model.streamCopy(nextConfig.stream)
			end

			Timings.remember(self.modeTimings, emitter, ids, nextConfig)

			if remember then
				remember()
			end

			if self.target == emitter and not self.closed then
				self:_read()
				self.revision += 1
				self.commitRevision += 1
				self:emit()
			end

			if self.options.committed then
				self.options.committed(false)
			end
		end,
	},
		nil
end

function Favorites.matchStarred(
	self: Contract.Binding,
	kind: string,
	field: string?,
	index: number?,
	label: string
): boolean
	self:refresh()
	local config = self.config
	if not config or self.readOnly or not self:groupEditing() then
		return false
	end

	local extra: Contract.Values? = nil

	if kind == "Life" then
		extra = { ["@Lifetime"] = self.snapshot["@Lifetime"], ["@LifeRange"] = self.snapshot["@LifeRange"] }
	elseif kind == "AutoPlay" then
		if not self.controlled then
			return false
		end

		extra = { ["@AutoPlay"] = self.autoPlay }
	end

	local intent =
		{ kind = kind :: any, field = field, index = index, matchStarred = true } :: GroupEmitterEdit.Intent

	return self:_configure(config, label, extra, nil, nil, intent)
end

return Favorites
