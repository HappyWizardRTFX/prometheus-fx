--!strict
-- Reads saved mouse controls.
local Reading = require(script.Parent.Reading)
local Conflicts = require(script.Parent.Conflicts)
local Catalogue = require(script.Parent.Catalogue)

local Loading = {}

function Loading.load(raw: any, legacy: any, mouseFormat: number?): { [string]: string }
	local out = table.clone(Catalogue.defaults)
	local oldPresetFormat = (mouseFormat or 0) < 6
	local old = { LeftShift = "Shift", LeftControl = "Ctrl", LeftAlt = "Alt", Off = "Off" }

	if oldPresetFormat then
		out.preserve = "Shift"
	end

	if type(legacy) == "string" and (old :: { [string]: string })[legacy] then
		out.preserve = (old :: { [string]: string })[legacy]
	end

	if type(raw) == "table" then
		local newSnap = raw.temporarySnap == nil and (mouseFormat or 0) < 3

		if mouseFormat == nil and raw.add == "Double-click" then
			out.add = "Left double-click"
		end

		-- Load all valid values together, so a legal swap of two modifiers survives.
		for id in Catalogue.defaults do
			if type(raw[id]) == "string" and table.find(Reading.options(Catalogue.byId[id]), raw[id]) then
				out[id] = raw[id]
			end
		end

		if (mouseFormat or 0) < 7 then
			for _, id in { "sortPresets", "moveCategory" } do
				if raw[id] == "Middle drag" and not Conflicts.conflict(out, id, Catalogue.defaults[id]) then
					out[id] = Catalogue.defaults[id]
				end
			end
		end

		if (mouseFormat or 0) < 4 and (raw.quickAdd == nil or raw.quickAdd == "Alt+Right click") then
			out.quickAdd = Catalogue.defaults.quickAdd
			if Conflicts.conflict(out, "quickAdd", out.quickAdd) then
				out.quickAdd = "Off"
			end
		end

		if (mouseFormat or 0) < 5 then
			local localDefault = raw.soloLocal == nil or raw.soloLocal == "Right click"
			local restoreDefault = raw.soloRestore == nil or raw.soloRestore == "Shift+Left click"

			if localDefault then
				out.soloLocal = Catalogue.defaults.soloLocal
			end

			if restoreDefault then
				out.soloRestore = Catalogue.defaults.soloRestore
			end

			for _, id in { "soloLocal", "soloRestore" } do
				if
					(if id == "soloLocal" then localDefault else restoreDefault)
					and Conflicts.conflict(out, id, out[id])
				then
					for _, binding in Reading.options(Catalogue.byId[id]) do
						if not Conflicts.conflict(out, id, binding) then
							out[id] = binding
							break
						end
					end
				end
			end
		end

		-- A newly introduced binding yields to an existing customized gesture.
		for _, id in { "quickAdd", "moveItem", "selectNear", "selectAll", "previewRecent" } do
			if raw[id] == nil and Conflicts.conflict(out, id, out[id]) then
				out[id] = "Off"
			end
		end

		if newSnap then
			out.temporarySnap = "Off"

			-- The previous factory Ctrl magnet becomes Alt; retain deliberate
			-- custom swaps and choose a free modifier for the new gesture.
			if out.level == "Ctrl" and out.axis ~= "Alt" then
				out.level = "Alt"
			end
		end

		for _, spec in Catalogue.rows do
			if
				spec.choice == "modifier"
				and not (newSnap and spec.id == "temporarySnap")
				and not Conflicts.change(out, spec.id, out[spec.id])
			then
				out[spec.id] = spec.factory
			end
		end

		if newSnap then
			for _, key in { "Ctrl", "Alt", "Shift", "Off" } do
				if not Conflicts.conflict(out, "temporarySnap", key) then
					out.temporarySnap = key
					break
				end
			end
		end
	end

	if
		oldPresetFormat
		and out.preserve == "Shift"
		and not Conflicts.conflict(out, "preserve", Catalogue.defaults.preserve)
	then
		out.preserve = Catalogue.defaults.preserve
	end

	return out
end

function Loading.legacy(value: string): string
	return if value == "Off" then "Off" elseif value == "Ctrl" then "LeftControl" else "Left" .. value
end

return Loading
