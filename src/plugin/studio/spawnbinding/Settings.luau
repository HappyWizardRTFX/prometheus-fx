--!strict
-- Changes the values of a stream or a burst.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.SpawnModel)
local GroupEmitterEdit = require(script.Parent.Parent.GroupEmitterEdit)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Settings = {}

local function trackIntent(track: string | number, field: string?): GroupEmitterEdit.Intent?
	local streamIndex = Model.streamNumber(track)
	if streamIndex then
		return { kind = "Stream", index = if streamIndex > 1 then streamIndex else nil, field = field }
	end

	if type(track) == "number" then
		return { kind = "Burst", index = track, field = field }
	end

	return nil
end

function Settings.setValue(
	self: Contract.Binding,
	track: string | number,
	field: string,
	value: Schema.Value
): boolean
	self:refresh()

	if not self.config then
		return false
	end

	local c = Schema.copyV2(self.config)

	if Model.isStream(track) then
		local stream = Model.streamAt(c, track)
		if field ~= "rate" or not stream then
			return false
		end

		stream.rate = value
	else
		local burst = c.bursts[track :: number]
		if field ~= "count" or not burst then
			return false
		end

		burst.count = value
	end

	return self:_configure(c, "Edit " .. field, nil, nil, nil, trackIntent(track, field))
end

function Settings.setTiming(
	self: Contract.Binding,
	track: string | number,
	field: string,
	value: number
): boolean
	self:refresh()

	if
		not self.config
		or not ({
			start = true,
			forTime = true,
			on = true,
			pause = true,
			times = true,
			every = true,
			hold = true,
		} :: {
			[string]: boolean,
		})[field]
	then
		return false
	end

	if field == "hold" then
		if not Model.isStream(track) or not (value > -math.huge and value < math.huge) then
			return false
		end

		value = math.clamp(math.round(value * 100) / 100, 0.05, 5)
	end

	local c = Schema.copyV2(self.config)
	local target: any = if Model.isStream(track)
		then Model.streamAt(c, track)
		elseif type(track) == "number" then c.bursts[track]
		else nil
	if not target then
		return false
	end

	target[field] = value

	if Model.isStream(track) and field == "times" then
		target.endless = nil
	end

	return self:_configure(
		c,
		if field == "hold" then "Edit New pick every" else "Edit " .. field,
		nil,
		nil,
		nil,
		trackIntent(track, field)
	)
end

function Settings.setStreamEndless(self: Contract.Binding, on: boolean, track: string?): boolean
	self:refresh()
	local config = self.config
	local which = track or "stream"
	local current = Model.streamAt(config, which)
	if self.readOnly or not config or not current or current.mode ~= "Repeat" then
		return false
	end

	local nextConfig = Schema.copyV2(config)
	local stream = assert(Model.streamAt(nextConfig, which), "Repeat requires a Stream track")
	stream.endless = if on then true else nil

	return self:_configure(
		nextConfig,
		if on then "Repeat forever" else "Repeat forever off",
		nil,
		nil,
		nil,
		trackIntent(which, "endless")
	)
end

function Settings.setMode(self: Contract.Binding, track: string | number, mode: string): boolean
	self:refresh()

	if not self.config or (mode ~= "Forever" and mode ~= "Once" and mode ~= "Repeat") then
		return false
	end

	local c = Schema.copyV2(self.config)

	if Model.isStream(track) then
		local stream = Model.streamAt(c, track)
		if not stream then
			return false
		end

		stream.mode = mode :: any
	else
		local burst = c.bursts[track :: number]
		if not burst then
			return false
		end

		burst.mode = mode :: any
	end

	return self:_configure(c, "Change track mode", nil, nil, nil, trackIntent(track, "mode"))
end

function Settings.setWhenDone(self: Contract.Binding, mode: string): boolean
	self:refresh()

	if not self.config or (mode ~= "Complete" and mode ~= "Kill") then
		return false
	end

	return self:_configure(
		Helpers.whenDone(self, mode),
		"Change when done",
		nil,
		nil,
		nil,
		{ kind = "WhenDone" }
	)
end

function Settings.setVanishAt(self: Contract.Binding, value: number): boolean
	self:refresh()

	if not self.config or self.config.onFinish ~= "Kill" then
		return false
	end

	local c = Schema.copyV2(self.config)
	c.vanishAt = value
	return self:_configure(c, "Edit Vanish at", nil, nil, nil, { kind = "Vanish" })
end

function Settings.lifeValue(self: Contract.Binding): Schema.Value
	local hint = self.snapshot["@LifeRange"]
	local r = self.lifetime
	if
		(typeof(hint) == "Vector2" or typeof(hint) == "Vector3")
		and math.min(hint.X, hint.Y) == r.min
		and math.max(hint.X, hint.Y) == r.max
	then
		return Model.between(hint.X, hint.Y)
	end

	return if r.min == r.max
		then { kind = "Fixed", a = r.min }
		else { kind = "Between", min = r.min, max = r.max }
end

function Settings.setLife(self: Contract.Binding, value: Schema.Value): boolean
	self:refresh()

	if not self.target then
		return false
	end

	local a, b = Model.valueSides(value)
	if a ~= a or b ~= b or math.abs(a) == math.huge or math.abs(b) == math.huge then
		return false
	end

	a, b = math.clamp(a, 0, 20), math.clamp(b, 0, 20)
	local range = NumberRange.new(math.min(a, b), math.max(a, b))

	if self.readOnly then
		return false
	end

	if not self.config then
		return false
	end

	if
		value.kind == "Either"
		and (not self.features.lifeEitherBurst or (self.config.stream and not self.features.lifeEitherStream))
	then
		self.message = "Particle life Either needs the blocked Lifetime behavior check."
		self:emit()
		return false
	end

	local c = Schema.copyV2(self.config)
	c.lifeEither = if value.kind == "Either" then { a = a, b = b, pick = value.pick } else nil

	return self:_configure(c, "Edit particle life", {
		["@Lifetime"] = range,
		["@LifeRange"] = if value.kind == "Between" and a >= b then Vector2.new(a, b) else false,
	}, nil, nil, { kind = "Life" })
end

function Settings.setAutoPlay(self: Contract.Binding, value: boolean): boolean
	self:refresh()

	if not self.config or not self.controlled then
		return false
	end

	return self:_configure(
		self.config,
		"Change automatic playback",
		{ ["@AutoPlay"] = value },
		nil,
		nil,
		{ kind = "AutoPlay" }
	)
end

return Settings
