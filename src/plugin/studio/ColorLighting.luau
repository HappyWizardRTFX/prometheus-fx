--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Compiler = require(script.Parent.Parent.Shared.compile.ColorBrightness)
local Color = require(script.Parent.Parent.Shared.compile.NativeColorSequence)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Metadata = require(script.Parent.AuthoringMetadata)
local Store = require(script.Parent.DocumentStore)
local History = require(script.Parent.History)
local Storage = require(script.Parent.BrightnessStorage)
local Batch = require(script.Parent.BatchEdit)
local ActionHistory = require(script.Parent.ActionHistory)
local HttpService = game:GetService("HttpService")
local ChangeHistory = game:GetService("ChangeHistoryService")
local Lighting = {}
local adoptionPrefix = "PrometheusFX.NativeBrightness."

local modeAttribute, curveAttribute, projectionAttribute =
	"PFXColorMode", "PFXBrightnessCurve", "PFXBrightnessState"

type Exposure = Session.Exposure
type Change = { field: string, value: any }
export type EmissionGesture = { move: (number) -> boolean, finish: (boolean) -> () }
type ColorPoint = Types.ColorPoint
local modes = setmetatable({} :: { [Instance]: string }, { __mode = "k" })
local points, sequence = Storage.points, Storage.sequence
local payloadDefinition = table.clone(Definitions.Brightness)
payloadDefinition.attribute = Identity.authoring.brightnessPayload

type Decoded = {
	packed: boolean,
	curveWire: string?,
	gradientWire: string?,
	curve: Types.Document?,
	gradient: Types.Document?,
	original: Types.NativeSnapshot?,
	state: Storage.Projection?,
}

function Lighting.mode(emitter: Instance?): string
	if not emitter then
		return "Gradient"
	end
	local preference = modes[emitter]
	if preference then
		return preference
	end
	local raw = emitter:GetAttribute(curveAttribute)
	if type(raw) == "string" and Storage.isPacked(raw) then
		local payload, invalid = Metadata.read(emitter, payloadDefinition)
		local record = if invalid then nil else Storage.unpack(payload or raw)
		if record and (not payload or raw == Storage.summary(record)) then
			return record.mode
		end
	end
	return if emitter:GetAttribute(modeAttribute) == "Brightness" then "Brightness" else "Gradient"
end

function Lighting.selectMode(emitter: Instance, mode: string): boolean
	if mode ~= "Gradient" and mode ~= "Brightness" then
		return false
	end
	modes[emitter] = mode
	return true
end

local function projection(
	exposure: Exposure,
	baseBrightness: number,
	suspended: Exposure?,
	encodedGain: boolean?
): Storage.Projection
	return {
		active = suspended == nil,
		encodedGain = encodedGain,
		baseBrightness = baseBrightness,
		brightness = exposure.brightness,
		color = exposure.color,
		bakedBrightness = if suspended then suspended.brightness else nil,
		bakedColor = if suspended then suspended.color else nil,
	}
end

local function decode(exposure: Exposure): Decoded?
	local curveWire, gradientWire = exposure.curve, exposure.gradient
	local payload = exposure.brightnessPayload
	local packed = payload ~= nil or (curveWire ~= nil and Storage.isPacked(curveWire))
	local state: Storage.Projection?
	if packed then
		local encoded = payload or curveWire
		local data = if encoded then Storage.unpack(encoded) else nil
		if
			not data
			or (payload and curveWire ~= Storage.summary(data))
			or exposure.projection
			or exposure.colorMode
			or gradientWire
		then
			return nil
		end
		curveWire, gradientWire, state = data.curve, data.gradient, data.state
	else
		state = Storage.legacyState(exposure.projection)
		if exposure.projection and not state then
			return nil
		end
	end
	local curve, gradient, original
	if curveWire then
		curve = Store.decode(curveWire, Definitions.Brightness)
		if not curve then
			return nil
		end
	end
	if gradientWire then
		gradient, original = Store.decode(gradientWire, Definitions.Color)
		if not gradient then
			return nil
		end
	end
	return {
		packed = packed,
		curveWire = curveWire,
		gradientWire = gradientWire,
		curve = curve,
		gradient = gradient,
		original = original,
		state = state,
	}
end

local function captureExposure(emitter: ParticleEmitter): (Exposure, boolean)
	local stored, invalid = Metadata.read(emitter, Definitions.Color)
	local payload, invalidPayload = Metadata.read(emitter, payloadDefinition)
	local curve, state = emitter:GetAttribute(curveAttribute), emitter:GetAttribute(projectionAttribute)
	local mode = emitter:GetAttribute(modeAttribute)
	local bad = invalid
		or invalidPayload
		or emitter:GetAttribute(payloadDefinition.attribute) ~= nil
		or (mode ~= nil and mode ~= "Gradient" and mode ~= "Brightness")
		or (curve ~= nil and type(curve) ~= "string")
		or (state ~= nil and type(state) ~= "string")
	return {
		color = emitter.Color,
		brightness = emitter.Brightness,
		influence = emitter.LightInfluence,
		emission = emitter.LightEmission,
		gradient = stored,
		curve = if type(curve) == "string" then curve else nil,
		brightnessPayload = payload,
		projection = if type(state) == "string" then state else nil,
		colorMode = if type(mode) == "string" then mode else nil,
	},
		bad
end

function Lighting.validBrightnessStorage(emitter: ParticleEmitter): boolean
	local saved, invalid = captureExposure(emitter)
	if invalid then
		return false
	end
	if not saved.curve and not saved.brightnessPayload and not saved.projection and not saved.colorMode then
		return true
	end
	return decode(saved) ~= nil
end

local function flatCurve(definition: Types.PropertyDefinition, snapshot: Types.NativeSnapshot): Types.Document
	local doc = Store.import(snapshot.points, definition)
	doc.source.kind = "Curve"
	doc.source.channels = { value = doc.source.channels.value }
	return doc
end

function Lighting.new(emitter: ParticleEmitter)
	local lastStorage: Exposure? = nil
	local decoded: Decoded? = nil
	local function dataOf(saved: Exposure): Decoded?
		local last = lastStorage
		if
			not last
			or last.curve ~= saved.curve
			or last.brightnessPayload ~= saved.brightnessPayload
			or last.gradient ~= saved.gradient
			or last.projection ~= saved.projection
			or last.colorMode ~= saved.colorMode
		then
			lastStorage, decoded = saved, decode(saved)
		end
		return decoded
	end
	local lastNative: ColorSequence? = nil
	local lastGradient: Types.Document? = nil
	local lastSnapshot: Types.NativeSnapshot? = nil
	local function nativeSnapshot(color: ColorSequence): Types.NativeSnapshot
		local saved = lastSnapshot
		if lastNative == color and saved then
			return saved
		end
		local snapshot = Store.colorNative(points(color))
		lastNative, lastSnapshot, lastGradient = color, snapshot, nil
		return snapshot
	end
	local function nativeGradient(color: ColorSequence): Types.Document
		local snapshot = nativeSnapshot(color)
		local saved = lastGradient
		if saved then
			return saved
		end
		local keys = assert(snapshot.colorPoints, "Missing native Color points")
		local doc = Gradient.document(keys, Definitions.Color, Store.id)
		lastGradient = doc
		return doc
	end
	local function gradient(exposure: Exposure): Types.Document
		local data = dataOf(exposure)
		if data and data.gradient then
			local state = data.state
			if state then
				if state.color == exposure.color then
					return data.gradient
				end
			else
				if data.original and Store.sameNative(data.original, nativeSnapshot(exposure.color)) then
					return data.gradient
				end
			end
		end
		return nativeGradient(exposure.color)
	end
	local lastBrightness: number? = nil
	local lastScalar: Types.NativeSnapshot? = nil
	local function nativeBrightness(value: number): Types.NativeSnapshot
		local snapshot = lastScalar
		if lastBrightness == value and snapshot then
			return snapshot
		end
		local fresh =
			Store.native({ { t = 0, value = value, envelope = 0 }, { t = 1, value = value, envelope = 0 } })
		lastBrightness, lastScalar = value, fresh
		return fresh
	end
	local rejectedPreview: Exposure? = nil
	local function scalarReplaced(exposure: Exposure, data: Decoded?): boolean
		local state = data and data.state
		local rejected = rejectedPreview
		return state ~= nil
			and state.brightness ~= exposure.brightness
			and not (
				rejected
				and rejected.brightness == exposure.brightness
				and rejected.color == exposure.color
				and rejected.curve == exposure.curve
				and rejected.brightnessPayload == exposure.brightnessPayload
			)
	end
	local function authorCurve(definition: Types.PropertyDefinition, exposure: Exposure): Types.Document
		local data = dataOf(exposure)
		if data and data.curve and not scalarReplaced(exposure, data) then
			return data.curve
		end
		return flatCurve(definition, nativeBrightness(exposure.brightness))
	end
	local function capture(): (Exposure, boolean)
		return captureExposure(emitter)
	end
	local write = {
		color = function(value: ColorSequence)
			emitter.Color = value
		end,
		brightness = function(value: number)
			emitter.Brightness = value
		end,
		influence = function(value: number)
			emitter.LightInfluence = value
		end,
		emission = function(value: number)
			emitter.LightEmission = value
		end,
		gradient = function(value: string?)
			Metadata.write(emitter, Definitions.Color, value)
		end,
		curve = function(value: string?)
			emitter:SetAttribute(curveAttribute, value)
		end,
		brightnessPayload = function(value: string?)
			Metadata.write(emitter, payloadDefinition, value)
		end,
		projection = function(value: string?)
			emitter:SetAttribute(projectionAttribute, value)
		end,
		colorMode = function(value: string?)
			emitter:SetAttribute(modeAttribute, value)
		end,
	} :: { [string]: (any) -> () }
	local function field(state: Exposure, key: string): any
		return (state :: any)[key]
	end
	local fields = {
		"color",
		"brightness",
		"influence",
		"emission",
		"gradient",
		"curve",
		"brightnessPayload",
		"projection",
		"colorMode",
	}
	local emissionOwner: Exposure? = nil
	local function samePair(left: Exposure, right: Exposure): boolean
		for _, name in fields do
			if field(left, name) ~= field(right, name) then
				return false
			end
		end
		return true
	end
	local function restore(before: Exposure, owned: Exposure, restoreFields: { string })
		for i = #restoreFields, 1, -1 do
			local name = restoreFields[i]
			pcall(function()
				local live = capture()
				if field(live, name) == field(owned, name) and field(owned, name) ~= field(before, name) then
					write[name](field(before, name))
				end
			end)
		end
	end
	local function apply(before: Exposure, changes: { Change }): Exposure
		local expected = table.clone(before)
		local written: { string } = {}
		local function confirm()
			assert(emitter:IsDescendantOf(game), "The emitter was removed during the edit")
			local live, invalid = capture()
			assert(not invalid, "Invalid Color authoring storage")
			for _, name in fields do
				assert(field(live, name) == field(expected, name), "External " .. name .. " change preserved")
			end
		end
		local ok, problem = pcall(function()
			confirm()
			for _, change in changes do
				if field(expected, change.field) ~= change.value then
					(expected :: any)[change.field] = change.value
					table.insert(written, change.field)
					if change.field == "gradient" or change.field == "brightnessPayload" then
						local definition = if change.field == "gradient"
							then Definitions.Color
							else payloadDefinition
						Metadata.write(emitter, definition, change.value, confirm)
					else
						write[change.field](change.value)
						confirm()
					end
				end
			end
		end)
		if not ok then
			restore(before, expected, written)
			error(problem, 0)
		end
		return expected
	end
	local function appendPacked(changes: { Change }, before: Exposure, record: Storage.Record)
		table.insert(changes, { field = "curve", value = Storage.summary(record) })
		table.insert(changes, { field = "brightnessPayload", value = Storage.pack(record) })
		if before.projection then
			table.insert(changes, { field = "projection", value = nil })
		end
		if before.colorMode then
			table.insert(changes, { field = "colorMode", value = nil })
		end
		if before.gradient then
			table.insert(changes, { field = "gradient", value = nil })
		end
	end
	local function gradientWire(start: Exposure, data: Decoded): string
		local original = gradient(start)
		if original == data.gradient and data.gradientWire then
			return data.gradientWire
		end
		local wire, reason = Store.encode(original, nativeSnapshot(start.color), Definitions.Color)
		return assert(wire, reason)
	end
	local function nativeProjection(exposure: Exposure): Storage.Projection
		local state = projection(exposure, exposure.brightness)
		state.active = exposure.influence == 0
		return state
	end
	local function adoptNativeBrightness(appendTo: string?): boolean
		if not emitter:IsDescendantOf(game) then
			return false
		end
		local before, invalid = capture()
		local data = if invalid then nil else dataOf(before)
		if not data or not scalarReplaced(before, data) then
			return false
		end
		local state = assert(data.state, "Missing native projection")
		local original = gradient(before)
		local after = table.clone(before)
		local changes: { Change } = {}
		if state.color == before.color and state.active then
			local artifact = Color.compile(original, Definitions.Color, 0)
			if not artifact.colorPoints then
				return false
			end
			after.color = sequence(artifact.colorPoints)
			table.insert(changes, { field = "color", value = after.color })
		end
		local stored, reason = Store.encode(original, nativeSnapshot(after.color), Definitions.Color)
		assert(stored, reason)
		appendPacked(changes, before, {
			mode = Lighting.mode(emitter),
			gradient = stored,
			state = nativeProjection(after),
		})
		local canUndo, head = ChangeHistory:GetCanUndo()
		local append = appendTo ~= nil and canUndo and head == appendTo
		local name = if append then appendTo :: string else adoptionPrefix .. HttpService:GenerateGUID(false)
		local began, token =
			pcall(ChangeHistory.TryBeginRecording, ChangeHistory, name, "PFX: Reconcile native Brightness")
		if not began or not token then
			return false
		end
		local ok, problem = pcall(apply, before, changes)
		local finished, finishProblem = pcall(function()
			ActionHistory.finishRecording(
				token,
				if ok and append
					then Enum.FinishRecordingOperation.Append
					else Enum.FinishRecordingOperation.Commit
			)
			return true
		end)
		if not ok then
			error(problem, 0)
		end
		if not finished then
			error(finishProblem, 0)
		end
		return true
	end
	local function nativeBrightnessChanged()
		local failed = rejectedPreview
		if failed and emitter.Brightness ~= failed.brightness then
			rejectedPreview = nil
		end
	end
	local function compoundMetadata(
		scalar: boolean,
		encoded: string,
		start: Exposure,
		before: Exposure,
		artifact: Types.CompiledArtifact?,
		pending: boolean
	): { Change }
		local data = assert(dataOf(start), "Invalid Color authoring storage")
		local state = data.state
		local ownsBrightness = state ~= nil and state.brightness == start.brightness
		local accepted = artifact ~= nil
			and artifact.brightness == before.brightness
			and artifact.colorPoints ~= nil
			and sequence(artifact.colorPoints) == before.color
		local legacy = not data.packed
			and (
				start.curve ~= nil
				or start.projection ~= nil
				or start.colorMode ~= nil
				or start.gradient ~= nil
			)
		if not data.packed and ((not scalar and not accepted) or (pending and legacy)) then
			return { { field = if scalar then "curve" else "gradient", value = encoded } }
		end
		local record: Storage.Record = {
			mode = Lighting.mode(emitter),
			curve = if scalar then encoded else data.curveWire,
			gradient = if scalar then gradientWire(start, data) else encoded,
			state = state,
		}
		if accepted then
			record.state = projection(
				before,
				if state and ownsBrightness then state.baseBrightness else start.brightness,
				nil,
				true
			)
		elseif not scalar and not pending and scalarReplaced(start, data) then
			record.curve = nil
			record.state = nativeProjection(before)
		elseif not scalar and not pending and state and (not state.active or not data.curve) then
			local updated = table.clone(state)
			updated.color, updated.brightness = before.color, before.brightness
			updated.baseBrightness = before.brightness
			updated.bakedColor, updated.bakedBrightness = nil, nil
			record.state = updated
		end
		local changes: { Change } = {}
		appendPacked(changes, before, record)
		return changes
	end
	local function needsBrightnessReconciliation(): boolean
		local before, invalid = capture()
		local data = if invalid then nil else dataOf(before)
		return data ~= nil and scalarReplaced(before, data)
	end
	local function bind(definition: Types.PropertyDefinition): Session.PropertyBinding
		local scalar = definition.id == Definitions.Brightness.id
		local colorDefinition: Types.PropertyDefinition
		if scalar then
			colorDefinition = table.clone(Definitions.Color)
			colorDefinition.absoluteTolerance = definition.absoluteTolerance
		else
			colorDefinition = definition
		end
		return {
			read = function()
				local current, invalid = capture()
				local data = dataOf(current)
				return {
					native = if scalar
						then nativeBrightness(current.brightness)
						else nativeSnapshot(current.color),
					metadata = if data then (if scalar then data.curveWire else data.gradientWire) else nil,
					invalidMetadata = invalid or data == nil,
					exposure = current,
				}
			end,
			alive = function()
				return emitter:IsDescendantOf(game)
			end,
			writable = function()
				return not scalar or emitter.LightInfluence == 0
			end,
			validateEdit = if scalar
				then function(doc)
					local _, problem = Compiler.nativePeak(doc.source.channels.value)
					return problem
				end
				else nil,
			importNative = function(native)
				return if scalar
					then flatCurve(definition, native)
					else Gradient.document(native.colorPoints or {}, definition, Store.id)
			end,
			keepAuthored = function(saved)
				local exposure = assert(saved.exposure, "Missing Color authoring exposure")
				local data = dataOf(exposure)
				if scalar then
					return not scalarReplaced(exposure, data)
				end
				local state = data and data.state
				return if state then exposure.color == state.color else nil
			end,
			compileDocument = function(doc, revision, basis, checkpoint)
				local saved = assert(basis.exposure, "Missing Color compilation baseline")
				local data = dataOf(saved)
				local state = data and data.state
				if
					scalar
					or (
						data
						and data.curve
						and state
						and state.active
						and saved.influence == 0
						and not scalarReplaced(saved, data)
					)
				then
					local colors = if scalar then gradient(saved) else doc
					local brightness = if scalar then doc else authorCurve(Definitions.Brightness, saved)
					return Compiler.compile(
						colors.source,
						brightness.source.channels.value,
						colorDefinition,
						revision,
						checkpoint
					)
				end
				return Color.compile(doc, colorDefinition, revision)
			end,
			writeArtifact = function(artifact)
				local before = capture()
				local compiled = assert(artifact.colorPoints, "Missing fitted Color keypoints")
				local changes: { Change } = { { field = "color", value = sequence(compiled) } }
				if artifact.brightness then
					assert(before.influence == 0, "Brightness curve needs Light influence 0")
					table.insert(changes, { field = "brightness", value = artifact.brightness })
				end
				apply(before, changes)
			end,
			writeSnapshot = function(native)
				if not scalar then
					local recorded = assert(native.colorPoints, "Missing recorded Color keypoints")
					apply(capture(), { { field = "color", value = sequence(recorded) } })
				end
			end,
			writeMetadata = function(value)
				apply(capture(), { { field = if scalar then "curve" else "gradient", value = value } })
			end,
			writeCompoundMetadata = function(encoded, baseline, snapshot, artifact, pending)
				local before = assert(snapshot.exposure, "Missing native pair after baking")
				local start = assert(baseline.exposure, "Missing native pair before editing")
				apply(before, compoundMetadata(scalar, encoded, start, before, artifact, pending))
			end,
			rollback = function(before, owned)
				local baseline = assert(before.exposure, "Missing Color rollback baseline")
				local expected = assert(owned.exposure, "Missing owned Color rollback state")
				local live = capture()
				restore(baseline, expected, fields)
				if live.brightness ~= expected.brightness then
					-- A writer reacting inside our failed preview already owns
					-- its scalar. Preserve the exact pair left by the rollback.
					rejectedPreview = capture()
				end
			end,
			observe = function(callback)
				local active, queued = true, false
				local function change()
					if queued or not active then
						return
					end
					queued = true
					task.defer(function()
						queued = false
						if active then
							local owned = emissionOwner
							if owned then
								local live, invalid = capture()
								if not invalid and samePair(live, owned) then
									return
								end
							end
							callback()
						end
					end)
				end
				-- The Color metadata observer also watches all carrier attributes.
				local stop = Metadata.observe(emitter, Definitions.Color, change)
				local connections =
					{ emitter.AncestryChanged:Connect(change), emitter.Destroying:Connect(change) }
				for _, name in { "Color", "Brightness", "LightInfluence", "LightEmission" } do
					table.insert(connections, emitter:GetPropertyChangedSignal(name):Connect(change))
				end
				for _, name in
					{ curveAttribute, projectionAttribute, modeAttribute, payloadDefinition.attribute }
				do
					table.insert(connections, emitter:GetAttributeChangedSignal(name):Connect(change))
				end
				return function()
					active = false
					stop()
					for _, connection in connections do
						connection:Disconnect()
					end
				end
			end,
		}
	end
	local function groupDocument(definition: Types.PropertyDefinition): (Types.Document?, Exposure?, string?)
		local before, invalid = capture()
		local data = if invalid then nil else dataOf(before)
		if not data then
			return nil, nil, "unsupported data"
		end
		if not data.packed and (before.curve or before.projection or before.colorMode) then
			return nil, nil, "legacy import"
		end
		if scalarReplaced(before, data) then
			return nil, nil, "Properties changed"
		end
		local scalar = definition.id == Definitions.Brightness.id
		if scalar and before.influence ~= 0 then
			return nil, nil, "Light influence"
		end
		local document = if scalar then authorCurve(definition, before) else gradient(before)
		return document, before, nil
	end
	local function groupArtifact(
		definition: Types.PropertyDefinition,
		before: Exposure,
		document: Types.Document,
		revision: number
	): Types.CompiledArtifact
		local compiler = assert(bind(definition).compileDocument, "Missing Color compiler")
		local native = if definition.id == Definitions.Brightness.id
			then nativeBrightness(before.brightness)
			else nativeSnapshot(before.color)
		return compiler(document, revision, { native = native, exposure = before })
	end
	local function batchPlan(before: Exposure, changes: { Change }): Batch.Plan
		local expected = table.clone(before)
		local parent = emitter.Parent
		local journal: { Batch.Field } = {}
		for _, change in changes do
			local name, value = change.field, change.value
			local previous = field(expected, name)
			if value ~= previous then
				(expected :: any)[name] = value
				table.insert(journal, {
					before = previous,
					after = value,
					read = function()
						local current, invalid = capture()
						assert(not invalid, "Invalid Color authoring storage")
						return field(current, name)
					end,
					write = write[name],
				})
			end
		end
		local function matches(wanted: Exposure): boolean
			local current, invalid = capture()
			return not invalid and samePair(current, wanted)
		end
		return {
			fields = journal,
			guard = function()
				return emitter.Parent == parent and emitter:IsDescendantOf(game)
			end,
			preflight = function()
				return matches(before)
			end,
			verify = function()
				assert(
					matches(expected),
					"A dependent Color or lighting value changed; external data preserved."
				)
			end,
		}
	end
	local function groupPlan(
		definition: Types.PropertyDefinition,
		before: Exposure,
		document: Types.Document,
		artifact: Types.CompiledArtifact
	): Batch.Plan
		assert(
			artifact.status ~= "Rejected" and artifact.status ~= "Unsupported",
			table.concat(artifact.diagnostics, " ")
		)
		local colorPoints = assert(artifact.colorPoints, "Missing Color keypoints for the group")
		local color = sequence(colorPoints)
		local scalar = definition.id == Definitions.Brightness.id
		local after = table.clone(before)
		after.color = color
		local changes: { Change } = { { field = "color", value = color } }
		if artifact.brightness then
			assert(before.influence == 0, "Brightness curve needs Light influence 0")
			after.brightness = artifact.brightness
			table.insert(changes, { field = "brightness", value = after.brightness })
		end
		document = table.clone(document)
		document.pendingNative = false
		local native = if scalar then nativeBrightness(after.brightness) else nativeSnapshot(after.color)
		local encoded, invalid = Store.encode(document, native, definition)
		assert(encoded, invalid)
		for _, change in compoundMetadata(scalar, encoded, before, after, artifact, false) do
			table.insert(changes, change)
		end
		return batchPlan(before, changes)
	end
	local function beginEmission(): EmissionGesture?
		local before, invalid = capture()
		if invalid or not dataOf(before) or emissionOwner then
			return nil
		end
		local history = History.new()
		local token = history.begin("Light emission")
		if not token then
			return nil
		end
		emissionOwner = before
		local expected = before
		local active = true
		return {
			move = function(value)
				if not active or not (value >= 0 and value <= 1) then
					return false
				end
				local ok, nextExposure =
					pcall(apply, expected, { { field = "emission", value = Store.float32(value) } })
				if ok then
					emissionOwner, expected = nextExposure, nextExposure
				end
				return ok
			end,
			finish = function(cancel)
				if not active then
					return
				end
				active, emissionOwner = false, nil
				if cancel then
					pcall(restore, before, expected, { "emission" })
				end
				local finished, problem = pcall(function()
					history.finish(token)
					return true
				end)
				if not finished then
					warn("PFX could not finish Light emission history: " .. ErrorText.clean(problem))
				end
			end,
		}
	end
	local function lightingChanges(before: Exposure, data: Decoded, name: string, value: number): { Change }
		if name == "LightEmission" then
			return { { field = "emission", value = Store.float32(value) } }
		end
		local changes: { Change } = { { field = "influence", value = value } }
		local state = data.state
		if not state or before.influence == value then
			return changes
		end
		local ownsColor = before.color == state.color
		local ownsBrightness = before.brightness == state.brightness
		local useSceneLight = value > 0
		if
			(useSceneLight and (not state.active or not (ownsColor or ownsBrightness)))
			or (not useSceneLight and not (ownsColor and ownsBrightness))
		then
			return changes
		end
		local after = table.clone(before)
		local encodedGain = state.encodedGain
		if useSceneLight then
			if ownsColor then
				local result = Color.compile(gradient(before), Definitions.Color, 0)
				assert(result.colorPoints, table.concat(result.diagnostics, " "))
				after.color = sequence(result.colorPoints)
			end
			if ownsBrightness then
				after.brightness = state.baseBrightness
			end
		else
			local authored = authorCurve(Definitions.Brightness, before)
			local result = Compiler.compile(
				gradient(before).source,
				authored.source.channels.value,
				Definitions.Color,
				0
			)
			if result.colorPoints and result.brightness then
				after.color, after.brightness = sequence(result.colorPoints), result.brightness
				encodedGain = true
			elseif state.bakedColor and state.bakedBrightness then
				after.color, after.brightness = state.bakedColor, state.bakedBrightness
			else
				error(table.concat(result.diagnostics, " "), 0)
			end
		end
		table.insert(changes, { field = "color", value = after.color })
		table.insert(changes, { field = "brightness", value = after.brightness })
		appendPacked(changes, before, {
			mode = Lighting.mode(emitter),
			curve = data.curveWire,
			gradient = gradientWire(before, data),
			state = projection(
				after,
				if useSceneLight then after.brightness else state.baseBrightness,
				if useSceneLight then before else nil,
				encodedGain
			),
		})
		return changes
	end
	local function lighting(name: string, value: number): (boolean, string?)
		if
			value ~= value
			or value < 0
			or value > 1
			or (name ~= "LightInfluence" and name ~= "LightEmission")
		then
			return false, "Invalid lighting value"
		end
		if name == "LightInfluence" and value ~= 0 and value ~= 1 then
			return false, "Choose 0 or 1"
		end
		local before, invalid = capture()
		local data = dataOf(before)
		if invalid or not data then
			return false, "Invalid Color authoring storage"
		end
		local prepared, changes = pcall(lightingChanges, before, data, name, value)
		if not prepared then
			return false, ErrorText.clean(changes)
		end
		local changed = false
		for _, change in changes do
			changed = changed or field(before, change.field) ~= change.value
		end
		if not changed then
			return true, nil
		end
		local history = History.new()
		local token = history.begin(if name == "LightInfluence" then "Light influence" else "Light emission")
		if not token then
			return false, "Another history recording is active"
		end
		local ok, problem = pcall(function()
			apply(before, changes)
			return ""
		end)
		local closed, failure = pcall(function()
			history.finish(token)
			return ""
		end)
		if not closed then
			return false, ErrorText.clean(failure)
		end
		return ok, if ok then nil else ErrorText.clean(problem)
	end
	local function groupLighting(before: Exposure, name: string, value: number): Batch.Plan
		assert(value >= 0 and value <= 1, "Invalid group lighting value")
		assert(name == "LightEmission" or name == "LightInfluence", "Invalid group lighting control")
		local data = assert(dataOf(before), "Missing Color exposure for group lighting")
		return batchPlan(before, lightingChanges(before, data, name, value))
	end

	return {
		bind = bind,
		groupDocument = groupDocument,
		groupArtifact = groupArtifact,
		groupPlan = groupPlan,
		groupLighting = groupLighting,
		nativeBrightnessChanged = nativeBrightnessChanged,
		needsBrightnessReconciliation = needsBrightnessReconciliation,
		adoptNativeBrightness = adoptNativeBrightness,
		lighting = lighting,
		beginEmission = beginEmission,
		original = function(baseline: Exposure?): Types.Document
			return gradient(baseline or (capture()))
		end,
		readLighting = function()
			return {
				influence = emitter.LightInfluence,
				emission = emitter.LightEmission,
				brightness = emitter.Brightness,
				color = emitter.Color,
			}
		end,
		baked = function(): boolean
			local actual = capture()
			local data = dataOf(actual)
			local state = data and data.state
			return state ~= nil
				and state.active
				and actual.influence == 0
				and actual.brightness == state.brightness
				and actual.color == state.color
		end,
		appliedDisplay = function(colors: { ColorPoint }): { ColorPoint }
			local actual = capture()
			local data = dataOf(actual)
			local authored = data and data.curve
			local state = data and data.state
			local ownsColor = state ~= nil and state.color == actual.color
			if
				authored
				and state
				and ownsColor
				and state.brightness == actual.brightness
				and not authored.pendingNative
			then
				return Compiler.display(colors, authored.source.channels.value)
			end
			return Compiler.nativeDisplay(
				colors,
				points(actual.color),
				actual.brightness,
				if state and state.active and ownsColor then state.encodedGain else nil
			)
		end,
	}
end

export type Controller = typeof(Lighting.new(nil :: any))
-- A Properties edit belongs to its emitter even when the editor selects another.
function Lighting.nativeObserver()
	type Pending = { model: Controller, recording: boolean, previousHead: string? }
	local pending: { [ParticleEmitter]: Pending } = {}
	local adopted: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local selected: ParticleEmitter? = nil
	local selectedModel: Controller? = nil
	local brightness: RBXScriptConnection? = nil
	local closed, queued = false, false
	local appendHead: string? = nil
	local function schedule()
		if closed or queued or next(pending) == nil then
			return
		end
		queued = true
		task.defer(function()
			queued = false
			if closed or ChangeHistory:IsRecordingInProgress() then
				return
			end
			local head = appendHead
			appendHead = nil
			local canUndo, currentHead = ChangeHistory:GetCanUndo()
			for emitter, entry in pending do
				pending[emitter] = nil
				local receipt = if canUndo
						and entry.recording
						and currentHead ~= entry.previousHead
					then currentHead
					else head
				local ok, changed = pcall(entry.model.adoptNativeBrightness, receipt)
				if ok and changed then
					adopted[emitter] = true
				end
			end
		end)
	end
	local function enqueue(emitter: ParticleEmitter, model: Controller)
		local recording = ChangeHistory:IsRecordingInProgress()
		if not pending[emitter] or recording then
			local canUndo, head = ChangeHistory:GetCanUndo()
			pending[emitter] =
				{ model = model, recording = recording, previousHead = if canUndo then head else nil }
		end
		schedule()
	end
	local function replayed(name: string)
		appendHead = nil
		if name:sub(1, #adoptionPrefix) == adoptionPrefix then
			return
		end
		if selected and selectedModel then
			enqueue(selected, selectedModel)
		end
		for emitter in adopted do
			if emitter ~= selected and emitter:IsDescendantOf(game) then
				local entry = pending[emitter]
				local model = if entry then entry.model else Lighting.new(emitter)
				if model.needsBrightnessReconciliation() then
					enqueue(emitter, model)
				end
			end
		end
	end
	local finished = ChangeHistory.OnRecordingFinished:Connect(function(name, _, _, operation)
		if
			operation == Enum.FinishRecordingOperation.Commit
			and next(pending)
			and name:sub(1, #adoptionPrefix) ~= adoptionPrefix
		then
			appendHead = name
		end
		schedule()
	end)
	local undo = ChangeHistory.OnUndo:Connect(replayed)
	local redo = ChangeHistory.OnRedo:Connect(replayed)
	local function bind(emitter: ParticleEmitter?, model: Controller?)
		if brightness then
			brightness:Disconnect()
			brightness = nil
		end
		-- Deferred delivery can leave a native write unseen by the old signal.
		if
			selected
			and selectedModel
			and selected:IsDescendantOf(game)
			and selectedModel.needsBrightnessReconciliation()
		then
			enqueue(selected, selectedModel)
		end
		selected, selectedModel = emitter, model
		if emitter and model then
			if model.needsBrightnessReconciliation() then
				enqueue(emitter, model)
			end
			brightness = emitter:GetPropertyChangedSignal("Brightness"):Connect(function()
				model.nativeBrightnessChanged()
				enqueue(emitter, model)
			end)
		end
	end
	return {
		bind = bind,
		close = function()
			closed = true
			if brightness then
				brightness:Disconnect()
			end
			finished:Disconnect()
			undo:Disconnect()
			redo:Disconnect()
			table.clear(pending)
			table.clear(adopted)
			selected, selectedModel = nil, nil
		end,
	}
end

return Lighting
