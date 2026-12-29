--!strict
-- Saves what the user changes in Settings.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local QuickCodec = require(script.Parent.Parent.Parent.editor.QuickFavoriteCodec)
local Contract = require(script.Parent.Contract)
local Migrating = require(script.Parent.Migrating)
local Merging = require(script.Parent.Merging)
local Writing = require(script.Parent.Writing)

local UserSettings = {}

-- Replay only the user's changed fields. Bindings are independent inside their map.
function UserSettings.patchUserSettings(
	self: Contract.Store,
	model: Preferences.Settings,
	edits: { any },
	backwards: boolean
): (boolean, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return false, problem
	end

	self.busy = true
	local raw, failed = Writing.rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end

	local preferences = Preferences.load(Migrating.migrate(raw), model.tolerance)
	local effective = Migrating.pack(preferences)
	local intent = Read.copy(raw)
	local bindingPlans: { [string]: { [string]: string } } = {}

	for _, edit in edits do
		local field, member = edit.field, edit.member
		local expected = if backwards then edit.after else edit.before
		local desired = if backwards then edit.before else edit.after

		if field == "colorRamp" then
			if raw.colorRamp ~= nil and type(raw.colorRamp) ~= "table" then
				self.busy = false
				return false, "Unsupported gradient size format"
			end

			if not Read.equal(preferences.colorRamp, expected) then
				if Read.equal(model.colorRamp, expected) then
					model.colorRamp = preferences.colorRamp
				end

				self.busy = false
				return false, "Gradient size changed in another Studio window"
			end

			local rectangle = intent.colorRamp or {}

			for _, edge in { "left", "right", "top", "height" } do
				rectangle[edge] = if desired then desired[edge] else nil
			end

			intent.colorRamp = if next(rectangle) then rectangle else nil
			continue
		end

		if member and (field == "toleranceRecords" or field == "fitModeRecords") then
			local isTolerance = field == "toleranceRecords"
			local values: any = if isTolerance then preferences.tolerances else preferences.fitModes
			if not Read.equal(values[member], expected) then
				self.busy = false
				return false, "Settings changed in another Studio window"
			end

			intent[field] = Merging.applyRecordEdits(
				intent[field],
				{ [member] = desired },
				{ [member] = true },
				if isTolerance then "value" else "mode"
			)

			continue
		end

		local target = intent

		if field == "quickMenu" and raw.quickMenu ~= nil and not QuickCodec.valid(raw.quickMenu) then
			self.busy = false
			return false, "Unsupported Quick menu format"
		end

		local incoming = if field == "railOrder"
				or field == "railHidden"
				or field == "pathLines"
				or field == "pathThickness"
				or field == "pathColor"
				or field == "pathCustom"
			then effective[field]
			else raw[field]

		local baseline = effective[field]

		if member then
			if
				(incoming ~= nil and type(incoming) ~= "table")
				or (field == "mouse" and not Migrating.supportedMouse(raw))
			then
				self.busy = false
				return false, "Unsupported settings format"
			end

			if not intent[field] then
				intent[field] = if field == "quickMenu" then { version = 1, items = {} } else {}
			end

			target = intent[field]
			incoming = if incoming then incoming[member] else nil
			baseline = if baseline then baseline[member] else nil
		end

		if not Read.equal(if incoming == nil then baseline else incoming, expected) then
			self.busy = false

			if field == "pathColor" or field == "pathCustom" then
				model.pathColor, model.pathCustom = preferences.pathColor, preferences.pathCustom
				return false, "Paths color changed in another Studio window. Try again."
			end

			return false, "Settings changed in another Studio window"
		end

		target[member or field] = Read.copy(desired)

		if member and (field == "shortcuts" or field == "mouse") then
			local plan = bindingPlans[field]
			if not plan then
				local values = if field == "shortcuts" then preferences.shortcuts else preferences.mouse
				local fresh: { [string]: string } = table.clone(values)
				local stored = raw[field]

				-- Load can resolve a duplicate for display. Replay must verify
				-- the explicit current bindings that will still be on disk.
				if stored and (field == "shortcuts" or raw.mouseFormat == MouseGestures.settingsVersion) then
					for id in fresh do
						local saved = stored[id]
						if saved ~= nil then
							if type(saved) ~= "string" then
								self.busy = false
								return false, "Unsupported binding data; original preserved."
							end

							fresh[id] = saved
						end
					end
				end

				bindingPlans[field] = fresh
				plan = fresh
			end

			if plan[member] == nil or type(desired) ~= "string" then
				self.busy = false
				return false, "Choose a supported binding."
			end

			plan[member] = desired
		end
	end

	for kind, plan in bindingPlans do
		local valid, conflict = Writing.validateBindings(kind, plan)
		if not valid then
			self.busy = false
			return false, conflict
		end

		if kind == "mouse" and raw.mouseFormat ~= MouseGestures.settingsVersion then
			-- The checked mouse edit route records the current gesture format.
			-- Preserve foreign fields while committing the validated map.
			intent.mouseFormat = MouseGestures.settingsVersion

			for id, value in plan do
				intent.mouse[id] = value
			end
		end
	end

	Merging.repairRebase(self, raw)
	return Writing.writeChecked(self, model, Read.copy(model), raw, intent)
end

return UserSettings
