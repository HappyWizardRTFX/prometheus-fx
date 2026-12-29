--!strict
local Session = require(script.Parent.EditorSession)
local Scalar = require(script.Parent.Presets)
local Colors = require(script.Parent.ColorPresets)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Library = require(script.Parent.Parent.studio.ColorPresetStore)
local Types = require(script.Parent.Parent.Shared.Types)
local Preferences = require(script.Parent.Preferences)
local PreferenceStore = require(script.Parent.Parent.studio.PreferenceStore)
local CurveLibrary = require(script.Parent.CurveLibrary)
local CurvePreset = require(script.Parent.CurvePreset)

local Service = {}
function Service.new(pluginInstance: Plugin, getSession: () -> Session.Session?)
	local function curves(): (CurveLibrary.Model?, string?)
		local raw, available = PreferenceStore.read(pluginInstance)
		if not available then
			return nil, "Curve library is temporarily unavailable"
		end

		return CurveLibrary.decode(Preferences.load(raw, 0.01).curveLibrary)
	end

	return {
		list = function()
			local s = getSession()
			local result: { { id: string, name: string } } = {}

			if not s then
				return result
			end

			if s.definition.valueEditor == "ColorGradient" then
				for i, p in Colors.builtins do
					table.insert(result, { id = "builtin:" .. i, name = p.name })
				end

				for _, p in Library.read(pluginInstance) do
					table.insert(result, { id = p.id, name = p.name })
				end
			else
				for _, entry in Scalar.catalog do
					table.insert(result, { id = entry.id, name = entry.name })
				end

				local library = curves()
				if library then
					for _, id in library.order do
						local record = library.records[id]
						if record then
							table.insert(result, { id = id, name = record.name })
						end
					end
				end
			end

			return result
		end,

		resolve = function(
			id: string,
			preserveEnvelope: boolean?,
			mirrored: boolean?
		): (Types.Document?, string?)
			local s = getSession()
			if not s then
				return nil
			end

			local index = tonumber(string.match(id, "^builtin:(%d+)$"))

			if s.definition.valueEditor == "ColorGradient" then
				if mirrored then
					return nil, "Mirroring is available for numeric curves"
				end

				if index and Colors.builtins[index] then
					return Gradient.document(Colors.builtins[index].points, s.definition, Store.id)
				end

				for _, p in Library.read(pluginInstance) do
					if p.id == id then
						return Gradient.document(p.points, s.definition, Store.id)
					end
				end
			else
				if not Scalar.describe(id) then
					local library, problem = curves()
					if not library then
						return nil, problem
					end

					local record = library.records[id]
					if not record then
						return nil, "Saved curve no longer exists"
					end

					return CurvePreset.apply(
						record.data,
						s.definition,
						s:presetSource(preserveEnvelope),
						preserveEnvelope,
						mirrored
					)
				end

				return Scalar.makeId(
					id,
					s.definition,
					s:presetSource(preserveEnvelope),
					preserveEnvelope,
					mirrored
				)
			end

			return nil
		end,

		save = function(name: string)
			local s = getSession()
			if not s or s.definition.valueEditor ~= "ColorGradient" then
				return { status = "Unsupported" }
			end

			if #name < 1 or #name > 80 then
				return { status = "Rejected", message = "Use a name of 1 to 80 bytes" }
			end

			local id = Store.id()
			local ok, err = Library.add(pluginInstance, {
				id = id,
				name = name,
				points = Gradient.points(s.document.source),
			})

			return { status = if ok then "Saved" else "Rejected", id = if ok then id else nil, message = err }
		end,
	}
end

return Service
