--!strict
-- Portable editor state shared by plugin snapshots and the standalone runtime.
-- Read-only projection: no editor mask is a game playback instruction.
local Http = game:GetService("HttpService")
local Schema = require(script.Parent.Schema)
local ScheduleText = require(script.Parent.ScheduleText)

local State = {
	soloAttribute = "PFX_Muted",
	legacySoloAttribute = "RTFX_Muted",
	previewAttribute = "PFX_PreviewMuted",
	previewLabel = "Muted in preview",
	previewAuthoring = "PFX_Authoring",
	previewRecovery = "PFX_PreviewRecovery",
	previewMuteOwner = "PFX_PreviewMuteOwner",
	previousSuffix = " [PFX muted]",
	legacySuffix = " [RTFX muted]",
}

export type SoloRecord = {
	v: number,
	owner: number,
	enabled: boolean,
	name: string,
	expectedEnabled: boolean,
	expectedName: string,
	expectedNative: boolean?,
}

function State.rawSolo(emitter: ParticleEmitter): (any, string?)
	local current, legacy =
		emitter:GetAttribute(State.soloAttribute), emitter:GetAttribute(State.legacySoloAttribute)
	if current ~= nil and legacy ~= nil and current ~= legacy then
		return nil, "conflict"
	end

	local raw = if current ~= nil then current else legacy
	if raw ~= nil and type(raw) ~= "string" then
		return nil, "invalid"
	end

	return raw, nil
end

function State.solo(emitter: ParticleEmitter): (SoloRecord?, string?)
	local raw, problem = State.rawSolo(emitter)
	if problem or raw == nil then
		return nil, problem
	end

	local action, original, user =
		raw:match("^(%a+) by PFX Solo%. Turn Solo off to restore%. %(was (%a+) · user (%d+)%)$")

	local name = emitter.Name
	local version = 3

	if not action then
		action, original, user, name = raw:match(
			"^(%a+) by PFX Solo%. Turn Solo off to restore%. %(was (%a+) · user (%d+) · name (.*)%)$"
		)

		version = 2
	end

	if action then
		local owner = tonumber(user)
		if
			not owner
			or owner >= math.huge
			or (action ~= "Hidden" and action ~= "Shown")
			or (original ~= "on" and original ~= "off")
		then
			return nil, "invalid"
		end

		local shown = action == "Shown"
		local oldName = name .. State.previousSuffix

		if emitter.Name == name .. State.legacySuffix then
			oldName = emitter.Name
		end

		return {
			v = version,
			owner = owner,
			enabled = original == "on",
			name = name,
			expectedEnabled = shown,
			expectedName = if version == 3 then emitter.Name else (if shown then name else oldName),
		},
			nil
	end

	local ok, v = pcall(Http.JSONDecode, Http, raw)
	if
		not ok
		or type(v) ~= "table"
		or (v.v ~= 1 and v.v ~= 4)
		or type(v.owner) ~= "number"
		or v.owner < 0
		or v.owner >= math.huge
		or v.owner % 1 ~= 0
		or type(v.enabled) ~= "boolean"
		or type(v.name) ~= "string"
		or type(v.expectedEnabled) ~= "boolean"
		or type(v.expectedName) ~= "string"
		or (v.expectedNative ~= nil and type(v.expectedNative) ~= "boolean")
	then
		return nil, "invalid"
	end

	return v :: SoloRecord, nil
end

export type PreviewRecord = {
	v: number,
	owner: string,
	user: number?,
	before: boolean,
	authored: boolean,
	expected: boolean,
	solo: string?,
}

function State.previewHolder(emitter: ParticleEmitter): (Configuration?, boolean)
	local child = emitter:FindFirstChild(State.previewAuthoring)
	if not child then
		return nil, false
	end

	if not child:IsA("Configuration") or child:GetAttribute("Format") ~= 1 then
		return nil, true
	end

	for _, sibling in emitter:GetChildren() do
		if sibling ~= child and sibling.Name == State.previewAuthoring then
			return nil, true
		end
	end

	return child, false
end

function State.previewWire(emitter: ParticleEmitter): (any, Configuration?, string?)
	local visible = emitter:GetAttribute(State.previewAttribute)
	local holder, conflict = State.previewHolder(emitter)
	local private = if holder then holder:GetAttribute(State.previewRecovery) else nil

	if visible ~= nil and visible ~= State.previewLabel then
		if private ~= nil then
			return nil, nil, "conflict"
		end

		return visible, nil, nil
	end

	if conflict and visible == State.previewLabel then
		return nil, nil, "conflict"
	end

	return private, holder, nil
end

function State.previewMuteStamp(raw: any): (number?, string?)
	if type(raw) ~= "string" then
		return nil, nil
	end

	local user, owner = raw:match("^1:(%d+):([%w%-]+)$")
	local id = tonumber(user)
	if not id or id >= math.huge or not owner or #owner > 128 then
		return nil, nil
	end

	return id, owner
end

function State.preview(emitter: ParticleEmitter): (PreviewRecord?, string?)
	local raw, _, problem = State.previewWire(emitter)
	if problem then
		return nil, problem
	end

	return State.decodePreview(raw)
end

function State.decodePreview(raw: any): (PreviewRecord?, string?)
	if raw == nil then
		return nil, nil
	end

	if type(raw) ~= "string" then
		return nil, "invalid"
	end

	local ok, value = pcall(Http.JSONDecode, Http, raw)
	if
		not ok
		or type(value) ~= "table"
		or value.v ~= 1
		or type(value.owner) ~= "string"
		or #value.owner == 0
		or #value.owner > 128
		or (value.user ~= nil and (type(value.user) ~= "number" or value.user < 0 or value.user >= math.huge or value.user % 1 ~= 0))
		or type(value.before) ~= "boolean"
		or type(value.authored) ~= "boolean"
		or value.expected ~= false
		or (value.solo ~= nil and type(value.solo) ~= "string")
	then
		return nil, "invalid"
	end

	return value :: PreviewRecord, nil
end

function State.authoredEnabled(emitter: ParticleEmitter): boolean
	local preview, previewProblem = State.preview(emitter)
	local record, soloProblem = State.solo(emitter)
	if previewProblem or soloProblem then
		return emitter.Enabled
	end

	if preview and emitter.Enabled == preview.expected then
		return if record then record.enabled else preview.authored
	end

	if record then
		local expected = if record.expectedNative ~= nil
			then record.expectedNative
			else record.expectedEnabled
		if emitter.Enabled == expected then
			return record.enabled
		end
	end

	return emitter.Enabled
end

function State.authoredName(emitter: ParticleEmitter): string
	local _, previewProblem = State.preview(emitter)
	if previewProblem then
		return emitter.Name
	end

	local record = State.solo(emitter)
	return if record and emitter.Name == record.expectedName then record.name else emitter.Name
end

function State.needsRecovery(emitter: ParticleEmitter): boolean
	return State.authoredEnabled(emitter) ~= emitter.Enabled or State.authoredName(emitter) ~= emitter.Name
end

local authoringKeys: { [string]: boolean } = {}

for _, key in
	{
		"PFX_Size_v1",
		"PFX_Transparency_v1",
		"PFX_Squash_v1",
		"PFX_Color_v1",
		"RTFX_Size_v1",
		"RTFX_Transparency_v1",
		"RTFX_Squash_v1",
		"RTFX_Color_v1",
		"PFX_BrightnessPayload_v1",
		"PFXBrightnessCurve",
		"PFXBrightnessState",
		"PFXColorMode",
		"PFXRangeOrder",
		"PFXLifeRange",
		"PFXStreamTimes",
		State.soloAttribute,
		State.legacySoloAttribute,
		State.previewAttribute,
		State.previewRecovery,
		State.previewMuteOwner,
	}
do
	authoringKeys[key] = true
end

for i = 2, Schema.maxStreams do
	authoringKeys["PFXStream" .. i .. "Times"] = true
end

local function hasRememberedStreamTimes(object: Instance): boolean
	if object:GetAttribute("PFXStreamTimes") ~= nil then
		return true
	end

	for i = 2, Schema.maxStreams do
		if object:GetAttribute("PFXStream" .. i .. "Times") ~= nil then
			return true
		end
	end

	return false
end

function State.stripAuthoring(root: Instance)
	local objects = root:GetDescendants()
	table.insert(objects, root)

	for _, object in objects do
		if
			object:IsA("ParticleEmitter")
			and hasRememberedStreamTimes(object)
			and object:GetAttribute(Schema.scheduleKey) == nil
		then
			-- Older v2 instances stored active repeat counts in this field.
			local config = Schema.readV2(object)
			if config then
				local text = ScheduleText.encode(config)

				for _, key in Schema.v2Keys do
					object:SetAttribute(key, nil)
				end

				object:SetAttribute(Schema.scheduleKey, text)
			end
		end

		for key in object:GetAttributes() do
			if authoringKeys[key] then
				object:SetAttribute(key, nil)
			end
		end

		if
			object:IsA("Configuration")
			and (object.Name == State.previewAuthoring or object.Name == "RTFX_Authoring")
			and object:GetAttribute("Format") == 1
			and #object:GetChildren() == 0
			and #object:GetTags() == 0
		then
			local attributes = object:GetAttributes()
			attributes.Format = nil
			if next(attributes) == nil then
				object:Destroy()
			end
		end
	end
end

return State
