--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Accuracy = require(script.Parent.Parent.editor.FitAccuracy)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Presets = require(script.Parent.Parent.editor.Presets)
local CurvePreset = require(script.Parent.Parent.editor.CurvePreset)
local Curves = require(script.Parent.Parent.editor.CurveLibrary)
local Builtins = require(script.Parent.Parent.editor.ColorPresets)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Target = require(script.Parent.TargetController)
local Store = require(script.Parent.DocumentStore)
local Library = require(script.Parent.ColorPresetStore)
local Texture = require(script.Parent.TextureId)
local TexturePlatform = require(script.Parent.TexturePlatform)
local Batch = require(script.Parent.BatchEdit)
local Spawn = require(script.Parent.SpawnBinding)
local ColorLighting = require(script.Parent.ColorLighting)

local Favorites = {}

type Guard = ({ ParticleEmitter }, boolean?) -> (() -> boolean, () -> boolean)

export type Ports = {
	plugin: Plugin,
	preferences: Preferences.Settings,
	curves: () -> (string?, string?),
	definition: (string) -> Types.PropertyDefinition?,
	session: () -> Session.Session?,
	targets: (boolean) -> ({ ParticleEmitter }?, string?),
	groupAuthoring: (() -> boolean)?,
	groupSelection: (() -> boolean)?,
	textureApplied: ((Texture.TextureRef, { ParticleEmitter }) -> ())?,
	guard: Guard,
}

function Favorites.changed(title: string, count: number?): Registry.Outcome
	if count == 0 then
		return { status = "Unchanged" }
	end

	local suffix = if count and count > 1 then " · " .. count .. " emitters" else ""
	return { status = "Applied", message = title .. suffix .. " · Ctrl+Z undoes", undo = true }
end

local function includeSkips(
	outcome: Registry.Outcome,
	reason: string?,
	skipped: number,
	detail: string?
): Registry.Outcome
	local note = if skipped > 0 then ("%d skipped (%s)"):format(skipped, detail or "Unavailable") else nil
	for _, text in { reason, note } do
		if text then
			outcome.message = if outcome.message then outcome.message .. " · " .. text else text
		end
	end

	return outcome
end

function Favorites.failure(message: string?): Registry.Outcome
	return { status = "Failed", message = message or "This action is unavailable right now." }
end

function Favorites.new(ports: Ports)
	local curveWire: string? = nil
	local curveModel: Curves.Model? = nil
	local loadedCurves, loadedGradients, gradientReadFailed = false, false, false
	local gradients: { [string]: Library.Preset } = {}
	local retainedGradients: { [string]: boolean }? = nil
	local readRetainedGradients = false
	local commands: { [string]: Registry.Command } = {}
	local builtinGradients: { [string]: Registry.Command } = {}
	local singleTargetAvailability, bulkTargetAvailability = {}, {}

	local function refresh()
		loadedCurves, loadedGradients, gradientReadFailed = false, false, false
		retainedGradients, readRetainedGradients = nil, false
		table.clear(commands)
	end

	local function readCurves(fresh: boolean): Curves.Model?
		if fresh or not loadedCurves then
			loadedCurves = true
			local wire = ports.curves()
			if wire ~= curveWire or not curveModel then
				curveWire, curveModel = wire, Curves.decode(wire)
			end
		end

		return curveModel
	end

	local function scalarProperty(): string?
		local session = ports.session()
		return if session and session.definition.valueType == "Scalar"
			then session.definition.property
			else nil
	end

	local function colorRecord(id: string, fresh: boolean): (string?, { Types.ColorPoint }?, boolean)
		local family, variant = id:match("^builtin:(%d+):(%d+)$")
		if family and variant then
			local palette = Builtins.builtins[tonumber(family) or 0]
			local points = if palette then palette.variants[tonumber(variant) or 0] else nil
			return if points then palette.name .. " " .. variant else nil, points, false
		end

		if fresh or not loadedGradients then
			loadedGradients = true
			local records, problem = Library.read(ports.plugin)
			gradientReadFailed = problem ~= nil
			table.clear(gradients)

			for _, record in records do
				gradients[record.id] = record
			end
		end

		local record = gradients[id:match("^mine:(.+)$") or id]
		return if record then record.name else nil, if record then record.points else nil, gradientReadFailed
	end

	local function missingGradient(id: string, readFailed: boolean, fresh: boolean): (string, boolean)
		local unavailable = "Gradient library is unavailable. Try again."

		if readFailed then
			return unavailable, false
		end

		if id:match("^builtin:") then
			return "Gradient removed.", false
		end

		if fresh or not readRetainedGradients then
			readRetainedGradients = true
			retainedGradients = Library.retainedIds(ports.plugin)
		end

		if not retainedGradients then
			return unavailable, false
		end

		local key = if id:match("^mine:") then id else "mine:" .. id
		if retainedGradients[key] then
			return "This gradient is unavailable.", false
		end

		return "Gradient removed.", true
	end

	local function applyProperty(
		targets: { ParticleEmitter },
		property: string,
		title: string,
		prepare: (Session.Session) -> (Types.Document?, string?)
	): Registry.Outcome
		local guard = ports.guard(targets, true)
		local source = ports.definition(property)
		if not source then
			return Favorites.failure()
		end

		local definition = table.clone(source)
		local preferences = ports.preferences
		local brightness = definition.id == Definitions.Brightness.id
		definition.keepInRange = if definition.valueType == "Scalar" and not brightness
			then preferences.keepInRange
			else nil
		if definition.valueEditor ~= "ColorGradient" and not brightness then
			local absolute, relative = Accuracy.resolve(
				source,
				preferences.fitModes[definition.id] or "Normal",
				preferences.tolerances[definition.id]
			)

			definition.absoluteTolerance, definition.relativeTolerance =
				absolute or definition.absoluteTolerance, relative or definition.relativeTolerance
		end

		local target = targets[1]
		local session = ports.session()
		local working: Target.Controller? = nil

		if
			ports.groupAuthoring
			and ports.groupAuthoring()
			and (not session or session.definition.id ~= definition.id)
		then
			return Favorites.failure("Open the property you want to edit on the group.")
		end

		if not session or session.definition.id ~= definition.id then
			local detached = Target.new(definition, function() end)
			session = detached:bind(target)
			working = detached
		end

		if not session then
			return Favorites.failure()
		end

		local s = session
		local ok, outcome = pcall(function(): Registry.Outcome
			if s.operation then
				return Favorites.failure("Finish the current edit first.")
			elseif not s:isEditable() then
				return Favorites.failure("The selected emitter is read-only.")
			end

			local epoch, revision = s.epoch, s.revision
			local document, problem = prepare(s)
			if not document then
				return Favorites.failure(problem)
			end

			if not guard() or epoch ~= s.epoch or revision ~= s.revision then
				return Favorites.failure("The selection changed. Try again.")
			end

			if not s:command({ kind = "Replace", preset = document, historyLabel = "PFX: " .. title }) then
				return Favorites.failure(s.message)
			end

			local operation = s.operation
			if not operation then
				return { status = "Unchanged" }
			end

			s:commit()
			s:settle()
			local result = s.lastResult
			if result and result.token == operation.token and not s.historyError then
				if result.status == "Applied" then
					s:rememberPreset(s.document.source, false)
					return Favorites.changed(title)
				elseif result.authorApplied then
					return { status = "Pending", message = s.message }
				end
			end

			return Favorites.failure(s.message)
		end)

		if working then
			working:close()
		end

		return if ok then outcome :: Registry.Outcome else Favorites.failure(ErrorText.clean(outcome))
	end

	local function resolve(id: string, target: any?): Registry.Command?
		local cached = builtinGradients[id] or commands[id]
		if cached then
			return cached
		end

		if not target then
			return nil
		end

		local title, icon, missing, execute
		local thumbnail: string? = nil
		local gradientThumbnail: { Types.ColorPoint }? = nil
		local builtinGradient = false
		local bulk = target.kind == "Texture"
		local availabilityKey = if bulk then bulkTargetAvailability else singleTargetAvailability
		local removed = false

		if target.kind == "Curve" then
			local preset = Presets.describe(target.presetId)
			local curves = readCurves(false)
			local record = if curves then curves.records[target.presetId] else nil
			title = if preset then preset.name elseif record then record.name else "Curve preset"
			icon = if preset then preset.icon else "PresetCustom"
			removed = curves ~= nil and table.find(curves.order, target.presetId) == nil
			missing = if removed
				then "Curve preset removed."
				elseif not preset and not record then "Curve library is unavailable."
				else nil

			execute = function(targets: { ParticleEmitter })
				local property = scalarProperty()
				if not property then
					return Favorites.failure("Open an editable numeric curve first.")
				end

				return applyProperty(targets, property, title .. " → " .. property, function(s)
					local latest = readCurves(true)
					if latest and not table.find(latest.order, target.presetId) then
						return nil, "Curve preset removed."
					end

					if preset then
						return Presets.makeId(
							target.presetId,
							s.definition,
							s:presetSource(false),
							false,
							false
						)
					end

					local current = if latest then latest.records[target.presetId] else nil
					if not current then
						return nil, "Curve preset removed."
					end

					return CurvePreset.apply(current.data, s.definition, s:presetSource(false), false, false)
				end)
			end
		elseif target.kind == "Gradient" then
			local name, swatch, readFailed = colorRecord(target.gradientId, false)
			gradientThumbnail = swatch
			builtinGradient = swatch ~= nil and target.gradientId:match("^builtin:") ~= nil

			if not name then
				missing, removed = missingGradient(target.gradientId, readFailed, false)
			end

			title, icon = name or "Gradient", "Color"

			execute = function(targets: { ParticleEmitter })
				return applyProperty(targets, "Color", title .. " → Color", function(s)
					local _, points, failed = colorRecord(target.gradientId, true)
					if not points then
						local reason = missingGradient(target.gradientId, failed, true)
						return nil, reason
					end

					return Gradient.document(points, s.definition, Store.id), nil
				end)
			end
		else
			local asset = Texture.parse(target.assetId)
			title, icon = "Texture " .. target.assetId, "Texture"
			thumbnail = if asset then Texture.uri(asset) else nil
			missing = if not asset then "This texture is unavailable." else nil

			execute = function(targets: { ParticleEmitter })
				if not asset then
					return Favorites.failure("This texture is unavailable.")
				end

				local current, contextCurrent = ports.guard(targets)
				local plans, failure, image =
					Texture.resolvePlans(targets, asset, TexturePlatform.resolveImage, current)
				if not plans or not image then
					return Favorites.failure(failure)
				end

				if
					TexturePlatform.cachedTextureStatus(Texture.uri(image)) == Enum.AssetFetchStatus.Failure
				then
					return Favorites.failure("This texture is unavailable.")
				end

				local count, problem = Batch.apply(plans, "Apply " .. title, current, contextCurrent)
				if count ~= nil and ports.textureApplied then
					ports.textureApplied(image, targets)
				end

				return if count then Favorites.changed(title, count) else Favorites.failure(problem)
			end
		end

		local command: Registry.Command = {
			id = id,
			title = title,
			icon = icon,
			thumbnail = thumbnail,
			gradientThumbnail = gradientThumbnail,
			group = target.kind,
			kind = "action",
			removed = removed,

			poll = function(context)
				if missing then
					return false, missing
				end

				local availability = context[availabilityKey]
				if not availability then
					-- One read of live Selection per scope in this synchronous menu refresh.
					-- Applying the command still resolves and guards the current targets.
					local targets, reason = ports.targets(bulk)
					availability = { allowed = targets ~= nil, reason = reason }
					context[availabilityKey] = availability
				end

				if availability.allowed and target.kind == "Curve" and not scalarProperty() then
					return false, "Open an editable numeric curve first."
				end

				return availability.allowed, availability.reason
			end,

			run = function()
				local targets, reason = ports.targets(bulk)
				return if targets and execute
					then (if bulk then includeSkips(execute(targets), reason, 0) else execute(targets))
					else Favorites.failure(reason)
			end,
		}

		if builtinGradient then
			builtinGradients[id] = command
		else
			commands[id] = command
		end

		return command
	end

	local function resetColor(): Registry.Outcome
		local targets, reason = ports.targets(true)
		if not targets then
			return Favorites.failure(reason)
		end

		if #targets == 1 and not (ports.groupSelection and ports.groupSelection()) then
			return applyProperty(targets, "Color", "Reset to white", function(s)
				return Gradient.document(Builtins.white, s.definition, Store.id), nil
			end)
		end

		local definition = ports.definition("Color")
		if not definition then
			return Favorites.failure()
		end

		local document = Gradient.document(Builtins.white, definition, Store.id)
		local plans: { Batch.Plan } = {}
		local planned: { ParticleEmitter } = {}
		local skipped, issue = 0, nil :: string?

		for _, emitter in targets do
			local ok, result = pcall(function()
				local model = ColorLighting.new(emitter)
				local _, exposure, problem = model.groupDocument(definition)
				local before = assert(exposure, problem or "Color is unavailable.")
				local artifact = model.groupArtifact(definition, before, document, 0)

				return model.groupPlan(definition, before, document, artifact)
			end)

			if ok then
				table.insert(plans, result)
				table.insert(planned, emitter)
			else
				skipped += 1
				issue = issue or ErrorText.clean(result)
			end
		end

		if #plans == 0 then
			return Favorites.failure(issue or reason)
		end

		local owns, contextCurrent = ports.guard(planned)
		local count, problem = Batch.apply(plans, "Reset to white", owns, contextCurrent)
		return if count
			then includeSkips(Favorites.changed("Reset to white", count), reason, skipped, issue)
			else Favorites.failure(problem)
	end

	return { resolve = resolve, refresh = refresh, resetColor = resetColor }
end

function Favorites.registerEmitter(
	registry: Registry.Registry,
	binding: Spawn.Binding,
	targetsFor: (boolean) -> ({ ParticleEmitter }?, string?),
	guard: Guard
)
	registry:register({
		id = "Emitter.MuteAllInPreview",
		title = "Mute all in preview",
		hint = "Mutes or unmutes all tracks of the selected emitter in preview.",
		icon = "EyeOff",
		group = "Emitter",
		kind = "action",

		poll = function()
			local targets, reason = targetsFor(true)
			return targets ~= nil and #targets > 0, reason
		end,

		run = function()
			local targets, reason = targetsFor(true)
			if not targets then
				return Favorites.failure(reason)
			end

			local owns = guard(targets)
			local ok, message = binding:muteAllInPreview(targets, owns)
			return if ok then { status = "Applied", message = message } else Favorites.failure(message)
		end,
	})

	local entries: { { id: string, title: string, bulk: boolean?, options: { Registry.Option }?, icon: string? } } =
		{
			{
				id = "Emitter.Mode",
				title = "Emitter mode",
				bulk = true,
				options = {
					{ value = "Stream", title = "Stream", icon = "ModeStream" },
					{ value = "Burst", title = "Burst", icon = "ModeBurst" },
					{ value = "Both", title = "Both", icon = "CardBoth" },
				},
			},
			{
				id = "Emitter.WhenDone",
				title = "When done",
				options = {
					{ value = "Complete", title = "Fade out" },
					{ value = "Kill", title = "Vanish" },
				},
			},
			{
				id = "Emitter.Track.Stream.Timing",
				title = "Stream",
				options = {
					{ value = "Forever", title = "Forever" },
					{ value = "Once", title = "Once" },
					{ value = "Repeat", title = "Repeat" },
				},
			},
			{ id = "Emitter.Track.Stream.ValueMode", title = "Spawn rate · Value mode" },
			{ id = "Emitter.AddBurst", title = "Add burst", icon = "ModeBurst" },
		}

	for _, entry in entries do
		local function current(): (any, string?)
			local targets, reason = targetsFor(true)
			if not targets then
				return nil, reason
			end

			local value: any
			local found = false

			for _, emitter in targets do
				local nextValue, issue = binding:favoriteCurrent(emitter, entry.id)
				if nextValue == nil then
					reason = reason or issue
					continue
				end

				if not found then
					value = nextValue
					found = true
				elseif value ~= nextValue then
					value = false
				end
			end

			return value, if found then nil else reason
		end

		registry:register({
			id = entry.id,
			title = entry.title,
			icon = entry.icon,
			group = "Emitter",
			kind = if entry.options then "choice" else "action",
			options = entry.options,

			poll = function()
				local latest, reason = current()
				return latest ~= nil, reason
			end,

			value = current,

			run = function(_, value)
				local targets, reason = targetsFor(true)
				if not targets then
					return Favorites.failure(reason)
				end

				local plans: { Batch.Plan } = {}
				local planned: { ParticleEmitter } = {}
				local skipped, issue = 0, nil :: string?

				for _, emitter in targets do
					local plan, problem = binding:prepareFavorite(emitter, entry.id, value)
					if not plan then
						skipped += 1
						issue = issue or problem
						continue
					end

					table.insert(plans, plan)
					table.insert(planned, emitter)
				end

				if #plans == 0 then
					return Favorites.failure(issue or reason)
				end

				local owns, contextCurrent = guard(planned)
				local title = registry:title(entry.id, value) or entry.title
				local count, problem = Batch.apply(plans, title, owns, contextCurrent)

				return if count
					then includeSkips(Favorites.changed(title, count), reason, skipped, issue)
					else Favorites.failure(problem)
			end,
		})
	end
end

return Favorites
