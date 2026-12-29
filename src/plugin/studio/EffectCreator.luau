--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local HttpService = game:GetService("HttpService")

local Creator = {}

local Marker = require(script.Parent.IsolationMarker)
local Temporary = require(script.Parent.TemporaryPreview)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local Snapshot = require(script.Parent.EmitterPresetSnapshot)
local Names = require(script.Parent.Parent.editor.PresetNames)
local Read = require(script.Parent.SettingsRead)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Group = require(script.Parent.GroupPreset)

export type Kind = "Full" | "PartEmitter" | "AttachmentEmitter" | "Emitter"

export type History = {
	begin: (string, string?) -> string?,
	commit: (string) -> (),
	cancel: (string) -> (),
	abort: ((string) -> ())?,
}

export type Preset = { name: string, data: Snapshot.Data, group: Group.Data? }

export type Result = {
	ok: boolean,
	message: string,
	root: Instance?,
	selected: Instance?,
	emitter: ParticleEmitter?,
}

local options: { { kind: string, label: string } } = {
	{ kind = "Full", label = "Part + Attachment + ParticleEmitter" },
	{ kind = "PartEmitter" :: Kind, label = "Part + ParticleEmitter" },
	{ kind = "AttachmentEmitter" :: Kind, label = "Attachment + ParticleEmitter" },
	{ kind = "Emitter" :: Kind, label = "ParticleEmitter" },
}
Creator.options = options

local parentHint = "Select one Part, or an Attachment or ParticleEmitter inside a Part."

function Creator.parent(selected: { Instance }): BasePart?
	if #selected ~= 1 then
		return nil
	end

	local instance = selected[1]
	if Temporary.is(instance) then
		return nil
	end

	if not instance:IsDescendantOf(game) then
		return nil
	end

	if Schema.isPartContainer(instance) then
		return instance :: BasePart
	end

	if instance:IsA("Attachment") or instance:IsA("ParticleEmitter") then
		local part = instance:FindFirstAncestorWhichIsA("BasePart")
		return if part and Schema.isPartContainer(part) then part :: BasePart else nil
	end

	return nil
end

function Creator.emitterParent(selected: { Instance }): Instance?
	if #selected ~= 1 then
		return nil
	end

	local object = selected[1]
	if Temporary.is(object) then
		return nil
	end

	if not object:IsDescendantOf(game) then
		return nil
	end

	if object:IsA("ParticleEmitter") then
		object = object.Parent :: Instance
	end

	if not object then
		return nil
	end

	if Schema.isPartContainer(object) then
		return object
	end

	if object:IsA("Attachment") then
		local parent = object:FindFirstAncestorWhichIsA("BasePart")
		if parent and (Schema.isPartContainer(parent) or parent == workspace.Terrain) then
			return object
		end
	end

	return nil
end

function Creator.availability(kind: Kind, selected: { Instance }): (boolean, string)
	if kind == "Full" or kind == "PartEmitter" then
		return true, ""
	elseif kind == "AttachmentEmitter" then
		local valid = Creator.parent(selected) ~= nil
		return valid, if valid then "" else parentHint
	elseif kind == "Emitter" then
		local valid = Creator.emitterParent(selected) ~= nil
		return valid, if valid then "" else "Select one Part, Attachment, or an emitter with a valid parent."
	end

	return false, "Unknown effect type."
end

-- BF-E33: the engine clips Name at100bytes, even inside UTF-8. Reserve the
-- unique suffix before assigning a synthesized name; preset spelling is intact.
local function numberedName(base: string, index: number, numberAtFront: boolean?): string
	local prefix, label = string.match(base, "^([A-Z])_(.+)$")
	local lead = if prefix and numberAtFront then string.format("%s_%02d_", prefix, index) else ""
	local suffix = if lead == "" then string.format("_%02d", index) else ""
	local title = if lead ~= "" then (label or base) else base
	local length = math.min(#title, 100 - #lead - #suffix)
	while length > 0 and not utf8.len(string.sub(title, 1, length)) do
		length -= 1
	end

	return lead .. string.sub(title, 1, length) .. suffix
end

local function uniqueName(parent: Instance, base: string, numberAtFront: boolean?): string
	local occupied: { [string]: boolean } = {}

	for _, child in parent:GetChildren() do
		occupied[child.Name] = true

		if child:IsA("ParticleEmitter") then
			occupied[Marker.authoredName(child)] = true
			local marker = Marker.read(child)
			if marker then
				occupied[marker.name] = true
			end
		end
	end

	local index = 1
	local name = numberedName(base, index, numberAtFront)
	while occupied[name] or (numberAtFront and occupied[numberedName(base, index)]) do
		index += 1
		name = numberedName(base, index, numberAtFront)
	end

	return name
end

local function finite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

-- One effect while it is being created. Everything in “created” is removed again after a failure.
type Work = {
	kind: Kind,
	parent: Instance,
	insertPoint: Vector3,
	guard: (() -> boolean)?,
	enroll: ((ParticleEmitter, string) -> () -> ())?,
	texture: (() -> string)?,
	recordingName: string,
	created: { Instance },
	owned: { [Instance]: boolean },
	prepared: ParticleEmitter?,
	members: { ParticleEmitter },
	root: Instance?,
	emitter: ParticleEmitter?,
	cancelEnrollment: (() -> ())?,
}

local studioHistory: History = {
	begin = function(name: string, displayName: string?)
		return ChangeHistoryService:TryBeginRecording(name, displayName or "PFX: Create effect")
	end,

	commit = function(token: string)
		ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Commit)
	end,

	cancel = function(token: string)
		ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Cancel)
	end,

	abort = function(token: string)
		-- After deleting only our created objects, retain unrelated writes
		-- made by callbacks. Native Cancel would undo those too (BF-E12).
		ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Commit)
	end,
}

-- Makes the emitters of a preset. They are not in the scene yet.
local function materialize(preset: Preset): (ParticleEmitter?, { ParticleEmitter }, string?)
	local members: { ParticleEmitter } = {}

	local accepted, _, invalidName = Names.validate(preset.name)
	if not accepted or accepted ~= preset.name then
		return nil, members, invalidName or "Unsupported preset name."
	end

	if preset.group then
		for _, data in preset.group.emitters do
			local made, invalid = Snapshot.materialize(data)
			if not made then
				for _, other in members do
					other:Destroy()
				end

				return nil, {}, invalid or "Unsupported emitter in the group."
			end

			table.insert(members, made)
		end

		return nil, members, nil
	end

	local prepared, invalid = Snapshot.materialize(preset.data)
	if not prepared then
		return nil, members, invalid or "Unsupported emitter preset."
	end

	return prepared, members, nil
end

local function createGroup(work: Work, group: Group.Data)
	local kind, parent, insertPoint, guard = work.kind, work.parent, work.insertPoint, work.guard
	local members, created, owned = work.members, work.created, work.owned
	local enroll, recordingName = work.enroll, work.recordingName

	-- G2: the whole structure is one recording, so one Undo removes it.
	for index, made in members do
		table.insert(created, made)

		if group.emitters[index].portableBurst then
			made:AddTag(Schema.burstTag)
		end

		if group.emitters[index].autoPlay then
			made:AddTag(Schema.tag)
		end

		if group.emitters[index].legacyAutoPlay then
			made:AddTag(Schema.legacyTag)
		end

		-- Snapshot.materialize already restored authored Enabled, including
		-- explicit Off and the defaults of older timed-stream snapshots.
		for _, child in made:GetDescendants() do
			owned[child] = true
		end
	end

	local base = if kind == "Full" or kind == "PartEmitter"
		then CFrame.new(insertPoint)
		else (parent :: BasePart).CFrame

	local roots = Group.build(group, kind, members, base, created, function(name, holder)
		return uniqueName(holder or parent, name, true)
	end)
	assert(#roots > 0, "The group created nothing")

	-- Reuse the standard numbering for generated VFX roots.
	-- Preserve the existing collision rule for authored roots.
	for _, made in roots do
		if not made:IsA("ParticleEmitter") and parent:FindFirstChild(made.Name) then
			local prefix = string.match(made.Name, "^([PA])_%d%d+_VFX$")
				or string.match(made.Name, "^([PA])_VFX_%d%d+$")
			if prefix then
				made.Name = uniqueName(parent, prefix .. "_VFX", true)
			else
				local stem = string.gsub(made.Name, "_%d+$", "")
				made.Name = uniqueName(parent, if stem == "" then made.Name else stem)
			end
		end
	end

	for _, object in created do
		owned[object] = true
	end

	assert(not guard or guard(), "The creation context changed before insertion.")

	for _, made in roots do
		made.Parent = parent
	end

	work.root, work.emitter = roots[1], members[1]

	if enroll then
		-- Cancel what was enrolled so far even if a later enroll fails.
		local cancels: { () -> () } = {}
		work.cancelEnrollment = function()
			for _, cancel in cancels do
				pcall(cancel)
			end
		end

		for _, made in members do
			table.insert(cancels, enroll(made, recordingName))
		end
	end

	for index, made in members do
		local actual, invalid = Snapshot.capture(made)
		assert(
			actual and Read.equal(actual, Snapshot.forCreation(group.emitters[index])),
			invalid or "A created group emitter did not match its preset"
		)
	end
end

-- Creates one emitter and, if the chosen type asks for them, the Part and the Attachment around it.
local function createSingle(work: Work, preset: Preset?)
	local kind, parent, insertPoint, guard = work.kind, work.parent, work.insertPoint, work.guard
	local prepared, created, owned = work.prepared, work.created, work.owned
	local enroll, texture, recordingName = work.enroll, work.texture, work.recordingName
	local target: Instance

	if kind == "Full" or kind == "PartEmitter" then
		local part = Instance.new("Part")
		table.insert(created, part)
		work.root, target = part, part
		part.Name = uniqueName(parent, "P_VFX", true)
		part.Size = Vector3.new(3, 1, 3)
		part.CFrame = CFrame.new(insertPoint)
		part.Anchored, part.Transparency, part.CastShadow = true, 1, false
		part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
		part.AudioCanCollide, part.EnableFluidForces, part.Massless = false, false, true
	else
		target = parent
	end

	if kind == "Full" or kind == "AttachmentEmitter" then
		local attachment = Instance.new("Attachment")
		table.insert(created, attachment)
		attachment.Name = uniqueName(target, "A_VFX", true)
		attachment.CFrame = CFrame.identity

		if work.root then
			attachment.Parent = target
		else
			work.root = attachment
		end

		target = attachment
	end

	do
		local fresh = prepared or Instance.new("ParticleEmitter")
		table.insert(created, fresh)

		if not preset then
			fresh.Rate = 10
			fresh.Lifetime = NumberRange.new(2)
			fresh.Texture = Defaults.normalizeTexture(if texture then texture() else nil)
		else
			if preset.data.portableBurst then
				fresh:AddTag(Schema.burstTag)
			end

			if preset.data.autoPlay then
				fresh:AddTag(Schema.tag)
			end

			if preset.data.legacyAutoPlay then
				fresh:AddTag(Schema.legacyTag)
			end
			-- Keep the authored On/Off value restored by materialize.
		end

		fresh.Name = uniqueName(target, if preset then "E_" .. preset.name else "E_ParticleVFX", true)
		for _, child in fresh:GetDescendants() do
			owned[child] = true
		end

		if work.root then
			fresh.Parent = target
		else
			work.root = fresh
		end

		work.emitter = fresh
	end

	assert(work.root, "Effect root missing")

	for _, object in created do
		owned[object] = true
	end

	assert(not guard or guard(), "The creation context changed before insertion.")
	work.root.Parent = parent

	if enroll and work.emitter then
		work.cancelEnrollment = enroll(work.emitter, recordingName)
	end

	if preset and work.emitter then
		local actual, invalid = Snapshot.capture(work.emitter)
		assert(
			actual and Read.equal(actual, Snapshot.forCreation(preset.data)),
			invalid or "Created emitter did not match the complete preset"
		)
	end
end

-- Removes what was created. Objects that got children from someone else stay.
local function removeCreated(work: Work): { [Instance]: boolean }
	local prepared, members, created, owned = work.prepared, work.members, work.created, work.owned

	if work.cancelEnrollment then
		pcall(work.cancelEnrollment)
	end

	local protected: { [Instance]: boolean } = {}

	for _, object in created do
		owned[object] = true
	end

	for _, object in created do
		for _, child in object:GetDescendants() do
			if not owned[child] then
				local carrier = child.Parent
				while carrier and owned[carrier] do
					protected[carrier], carrier = true, carrier.Parent
				end
			end
		end
	end

	for i = #created, 1, -1 do
		if not protected[created[i]] then
			created[i]:Destroy()
		end
	end

	if prepared and not owned[prepared] then
		prepared:Destroy()
	end

	for _, made in members do
		if not owned[made] then
			made:Destroy()
		end
	end

	return protected
end

-- Closes the history step of a failed creation. Returns a problem if that failed too.
local function closeFailed(work: Work, recording: History, token: string): string?
	local cancelled, cancelError = pcall(function()
		local abort = recording.abort
		if abort and #work.created > 0 then
			abort(token)
		else
			recording.cancel(token)
		end

		return ""
	end)

	return if cancelled then nil else ErrorText.clean(cancelError)
end

-- Says why this effect cannot be created here, and finds the object that will hold it.
local function findPlace(
	destination: Instance,
	kind: Kind,
	selected: { Instance },
	insertPoint: Vector3,
	preset: Preset?
): (Instance?, string)
	if preset and preset.group then
		-- The group reason comes first; a selection hint would hide it.
		local supported, unsupported = Group.supports(preset.group, kind)
		if not supported then
			return nil, unsupported or "This group cannot use that type."
		end
	end

	local available, reason = Creator.availability(kind, selected)
	local existing = if kind == "Emitter" then Creator.emitterParent(selected) else Creator.parent(selected)
	local parent = if kind == "Full" or kind == "PartEmitter" then destination else existing
	if not available or not parent or not parent:IsDescendantOf(game) then
		return nil, if reason ~= "" then reason else "The destination is no longer available."
	end

	if
		(kind == "Full" or kind == "PartEmitter")
		and not (finite(insertPoint.X) and finite(insertPoint.Y) and finite(insertPoint.Z))
	then
		return nil, "Studio's insertion point is unavailable."
	end

	return parent, ""
end

-- The optional container/history isolate native tests; product calls use Workspace
-- and the real ChangeHistoryService. Scene instances never belong to a UI Scope.
function Creator.new(
	container: Instance?,
	history: History?,
	enroll: ((ParticleEmitter, string) -> () -> ())?,
	texture: (() -> string)?
)
	local destination = container or workspace
	local recording: History = history or studioHistory

	return function(
		kind: Kind,
		selected: { Instance },
		insertPoint: Vector3,
		preset: Preset?,
		guard: (() -> boolean)?
	): Result
		if guard and not guard() then
			return { ok = false, message = "The creation context changed. Try again." }
		end

		local parent, reason = findPlace(destination, kind, selected, insertPoint, preset)
		if not parent then
			return { ok = false, message = reason }
		end

		local prepared: ParticleEmitter? = nil
		local members: { ParticleEmitter } = {}

		if preset then
			local problem: string?
			prepared, members, problem = materialize(preset)
			if problem then
				return { ok = false, message = problem }
			end
		end

		local recordingName = "PrometheusFX.CreateEffect." .. HttpService:GenerateGUID(false)
		local began, token =
			pcall(recording.begin, recordingName, if preset then "PFX: Create " .. preset.name else nil)
		if not began or not token then
			if prepared then
				prepared:Destroy()
			end

			for _, other in members do
				other:Destroy()
			end

			return {
				ok = false,
				message = "Another history recording is active. Finish it before creating an effect.",
			}
		end

		local work: Work = {
			kind = kind,
			parent = parent,
			insertPoint = insertPoint,
			guard = guard,
			enroll = enroll,
			texture = texture,
			recordingName = recordingName,
			created = {},
			owned = {},
			prepared = prepared,
			members = members,
			root = nil,
			emitter = nil,
			cancelEnrollment = nil,
		}

		local ok, err = pcall(function()
			assert(not guard or guard(), "The creation context changed. Try again.")

			if preset and preset.group then
				createGroup(work, preset.group)
			else
				createSingle(work, preset)
			end

			assert(not guard or guard(), "The creation context changed before confirmation.")
			recording.commit(token :: string)
		end)

		if not ok then
			local protected = removeCreated(work)
			local unclosed = closeFailed(work, recording, token :: string)

			return {
				ok = false,
				message = "Could not create effect: " .. ErrorText.clean(err) .. (if next(protected)
					then "; recovery retained a carrier with externally added children"
					else "") .. (if unclosed then "; could not close recording: " .. unclosed else ""),
			}
		end

		return {
			ok = true,
			message = "Effect created.",
			root = work.root,
			selected = work.emitter or work.root,
			emitter = work.emitter,
		}
	end
end

return Creator
