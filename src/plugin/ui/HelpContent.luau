--!strict
-- Data/format adapter for the one Tooltip controller; no GUI or input ownership.
local Source = require(script.Parent.Parent.editor.UIHelpData)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local Http = game:GetService("HttpService")

local Content = {}

export type Paragraph = { text: string, literal: boolean? }
export type Row = { combo: string, result: string }

export type Model =
	{ title: string, paragraphs: { Paragraph }, rows: { Row }, width: number?, footer: string? }

Content.style = Source.Style

local dependencies = {
	regular = { "small", "big" },
	lastStop = { "lastStopClick" },
	lastStopClick = { "lastStop" },
	allText = { "resetValue" },
}

function Content.bindingKey(
	section: string,
	id: string,
	mouse: { [string]: string },
	keys: { [string]: string }
): string
	if section == "Keys" then
		return (keys[id] or "") .. (if id == "FitSelection" then ":" .. (keys.FitAll or "") else "")
	end

	if section ~= "Mouse" then
		return ""
	end

	local key = Gestures.value(id, mouse)

	for _, other in dependencies[id] or {} do
		key ..= ":" .. Gestures.value(other, mouse)
	end

	return key
end

function Content.escape(value: string): string
	return (value:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

function Content.rich(value: string): string
	return (Content.escape(value):gsub("%*%*(.-)%*%*", '<font weight="600">%1</font>'))
end

-- Match original spans once: a Ctrl/Shift swap must not rewrite inserted text twice.
function Content.substitute(value: string, replacements: { [string]: string }): string
	local out, cursor = {}, 1
	while cursor <= #value do
		local at, ending, replacement = #value + 1, #value, ""

		for old, current in replacements do
			local first, last = value:find(old, cursor, true)
			if first and last and (first < at or (first == at and last > ending)) then
				at, ending, replacement = first, last, current
			end
		end

		if at > #value then
			table.insert(out, value:sub(cursor))
			break
		end

		table.insert(out, value:sub(cursor, at - 1))
		table.insert(out, replacement)
		cursor = ending + 1
	end

	return table.concat(out)
end

function Content.fromText(value: string, title: string?): Model
	local paragraphs = {}
	local heading, rest = title, value
	if not heading then
		local at = value:find("\n", 1, true)
		heading, rest =
			if at then value:sub(1, at - 1) else value, if at then value:sub(at + 1):gsub("^\n", "") else ""
	end

	for paragraph in (rest .. "\n\n"):gmatch("(.-)\n\n") do
		if paragraph ~= "" then
			table.insert(paragraphs, { text = paragraph })
		end
	end

	return {
		title = heading :: string,
		paragraphs = paragraphs,
		rows = {},
		width = if #paragraphs > 0 then 200 else nil,
	}
end

local function heldButton(value: string, word: string): string?
	local held = Gestures.parse(value)
	if not held then
		return nil
	end

	return (if held.ctrl then "Ctrl + " else "")
		.. (if held.shift then "Shift + " else "")
		.. (if held.alt then "Alt + " else "")
		.. held.button:lower()
		.. " "
		.. word
end

local function pressCombo(value: string): string?
	local held = Gestures.parse(value)
	if not held then
		return nil
	end

	return (if held.ctrl then "Ctrl + " else "")
		.. (if held.shift then "Shift + " else "")
		.. (if held.alt then "Alt + " else "")
		.. held.button
		.. "-press"
end

-- Help is written for the factory gestures. This names the gestures the user has chosen.
local function mouseReplacements(
	id: string,
	binding: string,
	mouse: { [string]: string }
): { [string]: string }
	local replacements: { [string]: string } = {}
	replacements["{key}"] = Gestures.label(Gestures.value(id, mouse))
	local spec = Gestures.byId[id]
	local authored = if id == "soloLocal" then "Right click" elseif spec then spec.factory else nil
	local factory = if authored then Gestures.parse(authored) else nil
	if factory and Gestures.value(id, mouse) ~= authored then
		local old = factory.button
			.. (
				if factory.action == "drag"
					then "-drag"
					elseif factory.action == "double-click" then "-double-click"
					else "-click"
			)

		local current = Gestures.label(Gestures.value(id, mouse))
		replacements[old] = current
		replacements[old:sub(1, 1):lower() .. old:sub(2)] = current:sub(1, 1):lower() .. current:sub(2)

		local held = Gestures.parse(Gestures.value(id, mouse))
		if held then
			replacements[factory.button:lower() .. " mouse button"] = (if held.ctrl then "Ctrl + " else "")
				.. (if held.shift then "Shift + " else "")
				.. (if held.alt then "Alt + " else "")
				.. held.button:lower()
				.. " mouse button"
		end
	end

	if id == "regular" then
		replacements["**Ctrl**"], replacements["**Shift**"] =
			"**" .. Gestures.label(Gestures.value("small", mouse)) .. "**",
			"**" .. Gestures.label(Gestures.value("big", mouse)) .. "**"
	elseif id == "lastStop" then
		replacements["Ctrl + Shift + click"] = Gestures.label(Gestures.value("lastStopClick", mouse))
	elseif id == "pan" then
		replacements["middle mouse button"] = heldButton(Gestures.value(id, mouse), "mouse button")
			or "right mouse button"
	elseif id == "lastStopClick" then
		if Gestures.value(id, mouse) == Gestures.byId[id].factory then
			replacements["{key}"] = binding
		else
			replacements["**Hold {key}** and **click once**"] = "**" .. Content.combo(id, mouse) .. "**"
		end

		replacements["Shift + double-click"] = Gestures.label(Gestures.value("lastStop", mouse))
			.. " + double-click"
	elseif id == "allText" then
		replacements["**Right-click inside a number field**"] = "**"
			.. Content.combo("allText", mouse)
			.. " inside a number field**"

		replacements["**Right-click the grey name above a number**"] = if Gestures.value("resetValue", mouse)
				== "Off"
			then "Resetting a value by its name is off. Enable it in Mouse settings"
			else "**" .. Content.combo("resetValue", mouse) .. " the grey name above a number**"
	end

	return replacements
end

function Content.card(
	section: string,
	id: string,
	mouse: { [string]: string },
	keys: { [string]: string },
	menus: { left: string?, right: string? }?
): Model?
	local family = Source[section]
	local record = if type(family) == "table" then family[id] else nil
	if not record then
		return nil
	end

	if section == "Mouse" and id == "soloRestore" then
		return Content.fromText(
			"**"
				.. Content.combo(id, mouse)
				.. "** on **Solo** to unmute every emitter that Solo muted, in the whole place.",
			record.title
		)
	end

	local replacements: { [string]: string } = {}

	if section == "Mouse" then
		replacements = mouseReplacements(id, record.binding, mouse)
	elseif section == "Keys" then
		replacements["{key}"] = Names.display(keys[id] or "")

		if id == "FitSelection" then
			replacements["**S**"] = "**" .. Names.display(keys.FitAll or "") .. "**"
		end
	end

	if menus and section == "Mouse" then
		if id == "openNew" and menus.left == "Ring" then
			replacements["**Create effect** menu"] = "**Ring** menu"
			replacements["Top icons: what to create. Below: your presets with their textures."] =
				"Inner ring: what to create. Outer ring: your presets with their textures."
		elseif id == "radial" and menus.right == "Off" then
			return Content.fromText("Right button on New: **Off**.", record.title)
		elseif id == "radial" and menus.right == "List" then
			return Content.fromText(
				"Right button on New: **List**. Right-click opens the list and it stays open.",
				record.title
			)
		end
	end

	return Content.fromText(Content.substitute(record.tip, replacements), record.title)
end

export type WorkingContext = {
	mouse: { [string]: string }?,
	keys: { [string]: string }?,
	preset: string?,
	kind: string?,
	left: string?,
	right: string?,
}

function Content.combo(id: string, mouse: { [string]: string }?): string
	local value = Gestures.label(Gestures.value(id, mouse or {}))
	return (value:gsub("Right click", "Right-click"):gsub("Middle click", "Middle-click"))
end

-- Captions and the few live labels inside master examples share one replacement
-- pass. Immutable canvas art and unrelated OS shortcuts stay untouched.
function Content.caption(
	section: string,
	id: string,
	value: string,
	mouse: { [string]: string },
	keys: { [string]: string }
): string
	if section == "Mouse" and id == "soloLocal" and value == "Same selection. Right-click Solo" then
		return "Same selection. " .. Content.combo(id, mouse) .. " Solo"
	elseif section == "Mouse" and id == "soloRestore" then
		local gesture = Gestures.value(id, mouse)

		if value == "Hold Shift and click Solo" then
			return Content.combo(id, mouse) .. " Solo"
		elseif value == "Shift" then
			return gesture:match("^(.*)%+[A-Za-z]+ click$") or ""
		end
	end

	local replacements: { [string]: string } = {}

	if section == "Keys" then
		local record = Source.Keys[id]
		if record and record.binding ~= "" then
			replacements[record.binding] = Names.display(keys[id] or "")
		end
	elseif section == "Mouse" then
		local spec = Gestures.byId[id]
		if spec then
			local current = Gestures.value(id, mouse)
			replacements["{key}"] = Gestures.label(current)

			if current ~= spec.factory and spec.kind ~= "builtin" then
				if spec.kind == "modifier" then
					replacements[spec.factory] = Gestures.label(current)
				else
					local old, held = Gestures.parse(spec.factory), Gestures.parse(current)
					if old then
						replacements[Gestures.label(spec.factory)] = Content.combo(id, mouse)
						local words = {}

						if held then
							if held.ctrl then
								table.insert(words, "Ctrl")
							end

							if held.shift then
								table.insert(words, "Shift")
							end

							if held.alt then
								table.insert(words, "Alt")
							end
						end

						local oldWords = {}

						if old.ctrl then
							table.insert(oldWords, "Ctrl")
						end

						if old.shift then
							table.insert(oldWords, "Shift")
						end

						if old.alt then
							table.insert(oldWords, "Alt")
						end

						if #oldWords > 0 then
							replacements[table.concat(oldWords, "+")] = if current == "Off"
								then "Off"
								else table.concat(words, "+")

							replacements[table.concat(oldWords, " + ")] = if current == "Off"
								then "Off"
								else table.concat(words, " + ")

							local actionWord = if old.action == "double-click"
								then "double-click"
								elseif old.action == "drag" then "drag"
								else "click"

							replacements[table.concat(oldWords, " + ") .. " + " .. actionWord] =
								Content.combo(id, mouse)
						end

						local action = if old.action == "drag"
							then "-drag"
							elseif old.action == "double-click" then "-double-click"
							else "-click"

						local now = Content.combo(id, mouse)
						replacements[old.button .. action] = now
						replacements[old.button:lower() .. action] = now:sub(1, 1):lower() .. now:sub(2)
					end
				end
			end
		end

		if id == "regular" then
			replacements.Ctrl, replacements.Shift =
				Gestures.label(Gestures.value("small", mouse)), Gestures.label(Gestures.value("big", mouse))
		elseif id == "pan" then
			replacements["middle button"] = heldButton(Gestures.value(id, mouse), "button") or "right button"
			replacements["Middle drag"] = Content.combo(id, mouse)
		elseif id == "sortPresets" or id == "moveCategory" then
			replacements["Middle-press"] = pressCombo(Gestures.value(id, mouse)) or Content.combo(id, mouse)
		end
	elseif section == "Curve" and id == "SnapGlow" then
		replacements.Ctrl = Gestures.label(Gestures.value("temporarySnap", mouse))
	end

	return Content.substitute(value, replacements)
end

function Content.working(id: string, context: WorkingContext?): Model?
	local record = Source.Working[id]
	if not record then
		return nil
	end

	local paragraphs, rows = {}, {}
	for _, paragraph in record.paragraphs do
		table.insert(paragraphs, { text = paragraph, literal = true })
	end

	for _, row in record.rows do
		table.insert(rows, { combo = row[1], result = row[2] })
	end

	local model: Model = {
		title = record.title,
		paragraphs = paragraphs,
		rows = rows,
		width = record.width,
		footer = record.footer,
	}

	if context and id == "Solo" then
		model.rows[2].combo = Content.combo("soloLocal", context.mouse)
		local chord = if context.keys then context.keys.SoloGlobal else nil
		if chord == "" then
			table.remove(model.rows, 4)
		elseif chord then
			model.rows[4].combo = Names.display(chord)
		end

		table.insert(
			model.rows,
			3,
			{ combo = Content.combo("soloRestore", context.mouse), result = "Unmute all emitters" }
		)
	elseif context and id == "Paths" then
		local chord = if context.keys then context.keys.TogglePaths else nil
		if chord == "" then
			table.remove(model.rows, 2)
		elseif chord then
			model.rows[2].combo = Names.display(chord)
		end
	elseif context and id == "Select" then
		model.rows[1].combo = Content.combo("selectNear", context.mouse)
		model.rows[1].result = "Select nearby emitters or return to your last emitter or group."
		model.rows[2].combo = Content.combo("selectAll", context.mouse)
		table.insert(model.rows, { combo = "Right click", result = "Return to the last single emitter" })
	elseif context and id == "New" then
		local structures = {
			Full = "Part ▸ Attachment ▸ Emitter",
			PartEmitter = "Part ▸ Emitter",
			AttachmentEmitter = "Attachment ▸ Emitter",
			Emitter = "Emitter",
		}

		local preset = context.preset or "Classic"
		model.paragraphs[1].text = Content.substitute(model.paragraphs[1].text, {
			["Part ▸ Attachment ▸ Emitter"] = structures[context.kind or "Full"] or "Emitter",
			ParticleVFX = preset,
		})

		model.rows[3].combo = Content.combo("repeatNew", context.mouse)
		model.rows[3].result = Content.substitute(model.rows[3].result, { ParticleVFX = preset })

		if context.left == "Ring" then
			model.rows[1].result = "Open the Ring menu"
		end

		if context.right == "Ring" then
			model.rows[2].result = "Choose in the Ring and release"
		elseif context.right == "Off" then
			table.remove(model.rows, 2)
		end
	end

	return model
end

function Content.gestureRows(model: Model, zone: string, mouse: { [string]: string })
	for _, spec in Gestures.rows do
		if not table.find(string.split(spec.zoneId, ","), zone) then
			continue
		end

		if Gestures.value(spec.id, mouse) == "Off" then
			continue
		end

		local combo = Content.combo(spec.id, mouse)

		if spec.kind == "modifier" then
			combo ..= " + " .. spec.action
		end

		table.insert(model.rows, { combo = combo, result = spec.title })
	end

	if #model.rows > 0 then
		model.width = model.width or 260
	end
end

function Content.plain(model: Model): string
	local parts = {}

	for _, paragraph in model.paragraphs do
		table.insert(parts, paragraph.text)
	end

	for _, row in model.rows do
		table.insert(parts, row.combo .. " — " .. row.result)
	end

	if model.footer then
		table.insert(parts, model.footer)
	end

	return if #parts == 0 then model.title else table.concat(parts, "\n\n")
end

function Content.apply(target: GuiObject, model: Model)
	local plain, encoded = Content.plain(model), Http:JSONEncode(model)
	if target:GetAttribute("HintContent") ~= encoded then
		target:SetAttribute("HintContent", encoded)
		target:SetAttribute("HintContentText", plain)
		target:SetAttribute("HintTitle", model.title)
	end

	if target:GetAttribute("Hint") ~= plain then
		target:SetAttribute("Hint", plain)
	end
end

function Content.read(target: GuiObject, fallback: string): Model
	local value = (target:GetAttribute("Hint") :: string?) or fallback
	local encoded = target:GetAttribute("HintContent")
	if type(encoded) == "string" and target:GetAttribute("HintContentText") == value then
		local ok, model = pcall(Http.JSONDecode, Http, encoded)
		if
			ok
			and type(model) == "table"
			and type(model.title) == "string"
			and type(model.paragraphs) == "table"
			and type(model.rows) == "table"
		then
			return model
		end
	end

	return Content.fromText(value)
end

return Content
