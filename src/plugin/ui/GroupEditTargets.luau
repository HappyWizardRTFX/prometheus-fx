--!strict
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Differences = require(script.Parent.Parent.studio.GroupDifferences)
local DiffMark = require(script.Parent.DiffMark)
local GroupDiffPopover = require(script.Parent.GroupDiffPopover)
local GroupEditView = require(script.Parent.GroupEditView)

type Target = { host: GuiObject, kind: DiffMark.Kind, options: DiffMark.Options?, focus: GuiObject }
type TargetsByKey = { [string]: Target }

type Track = {
	root: GuiObject,
	subtitle: GuiObject?,
	fields: {
		root: GuiObject,
		value: { caption: GuiObject?, hold: { chip: GuiObject }? },
		modes: { [string]: GuiObject? },
		slots: { [string]: GuiObject },
	},
}

type Layout = {
	buttons: { [string]: GuiObject? }?,
	life: { caption: GuiObject? },
	stream: Track,
	streams: { Track }?,
	rows: { Track },
}

type Emitter = {
	getLayout: () -> Layout?,
	footer: { buttons: { [string]: GuiObject? }, vanishCaption: GuiObject?, vanish: { box: GuiObject? } },
	inGame: { heading: GuiObject? },
}

type Color = { lightingLabels: { GuiObject } }

type Texture = {
	title: GuiObject?,
	source: GuiObject?,
	flipbook: { layout: GuiObject?, layoutIcon: GuiObject? }?,
}

local Targets = {}
function Targets.definition(id: string): typeof(Definitions.Brightness)?
	if id == Definitions.Brightness.id then
		return Definitions.Brightness
	end

	for _, def in Definitions.product do
		if def.id == id then
			return def
		end
	end

	return nil
end

local function guiObject(instance: Instance?): GuiObject?
	return if instance and instance:IsA("GuiObject") then instance else nil
end

local function visible(control: Instance?, parent: Instance): boolean
	while control and control ~= parent do
		if control:IsA("GuiObject") and not control.Visible then
			return false
		end

		control = control.Parent
	end

	return control == parent
end

function Targets.fields(
	module: string,
	emitter: Emitter?,
	details: { [string]: string? },
	color: Color?,
	brightness: boolean,
	texture: Texture?
): TargetsByKey
	local targets: TargetsByKey = {}
	local function add(
		key: string,
		host: GuiObject?,
		kind: DiffMark.Kind,
		options: DiffMark.Options?,
		focus: GuiObject?
	)
		if host then
			targets[key] = { host = host, kind = kind, options = options, focus = focus or host }
		end
	end

	local function caption(key: string, field: GuiObject?, focus: GuiObject?)
		if not field then
			return
		end

		add(key, field, "caption", {
			line = guiObject(field:FindFirstChild("CaptionText")) or field,
			hintOwner = field,
		}, focus)
	end

	if module == "Curves" and color and brightness then
		caption("LightInfluence", color.lightingLabels[1])
		caption("LightEmission", color.lightingLabels[2])
	elseif module == "Emitter" and emitter then
		local layout = emitter.getLayout()
		if not layout then
			return targets
		end

		-- Stack uses independent track controls and has no mode card.
		local modeKey = details.Mode
		local mode = if layout.buttons and modeKey then layout.buttons[modeKey] else nil
		add(
			"Mode",
			mode,
			"text",
			if mode then { line = guiObject(mode:FindFirstChild("Caption")) or mode, filled = true } else nil
		)

		caption("Life", layout.life.caption)

		local function track(row: Track, key: string)
			if not row.root.Visible then
				return
			end

			local fields = row.fields
			if not fields.root.Visible then
				caption(key .. ".value", row.subtitle)
				return
			end

			caption(key .. ".value", fields.value.caption)
			local timingKey = details[key .. ".mode"]
			local timing = if timingKey then fields.modes[timingKey] else nil
			add(key .. ".mode", timing, "text", { filled = true })

			for id, field in fields.slots do
				if field.Visible then
					caption(key .. "." .. id, guiObject(field:FindFirstChild("Caption")), field)
				end
			end

			local hold = fields.value.hold
			if string.match(key, "^Stream%d*$") ~= nil and hold and hold.chip.Visible then
				caption(key .. ".hold", fields.value.caption, hold.chip)
			end
		end

		track(layout.stream, "Stream")

		if layout.streams then
			for i, row in layout.streams do
				track(row, "Stream" .. tostring(i + 1))
			end
		end

		for i, row in layout.rows do
			track(row, "Burst" .. tostring(i))
		end

		local live = emitter.footer.buttons[if details.WhenDone == "Vanish" then "Kill" else "Complete"]
		if live then
			add("WhenDone", live, "text", { filled = true })
		end

		caption("Vanish", emitter.footer.vanishCaption, emitter.footer.vanish.box)
		caption("AutoPlay", emitter.inGame.heading)
	elseif module == "Texture" and texture then
		local section = texture.flipbook
		caption("Texture", texture.title, texture.source)

		if section then
			for _, key in
				{ "FlipbookLayout", "FlipbookSizeX", "FlipbookSizeY", "FlipbookFramerate", "FlipbookMode" }
			do
				add(key, section.layout, "icon", { icon = section.layoutIcon })
			end
		end
	end

	return targets
end

local function rowHint(row: Differences.Row, count: number): string
	return ("Differs on %d of %d · ★ %s · others: %s"):format(
		row.differing,
		count,
		row.starred,
		table.concat(row.others, ", ")
	)
end

function Targets.marks(
	context: GroupDiffPopover.Context,
	panel: GuiObject,
	rail: GuiObject,
	tabs: { [string]: TextButton },
	icons: { [string]: Frame },
	fields: TargetsByKey
): { [GuiObject]: GroupEditView.Mark }
	local nextMarks: { [GuiObject]: GroupEditView.Mark } = {}
	local function add(
		host: GuiObject?,
		kind: DiffMark.Kind,
		row: Differences.Row,
		options: DiffMark.Options?
	)
		if host and visible(host, panel) then
			local hint = rowHint(row, #context.roster.eligible)

			if nextMarks[host] then
				nextMarks[host].hint ..= "\n" .. hint
			else
				nextMarks[host] = { kind = kind, hint = hint, options = options }
			end
		end
	end

	for module, report in context.reports do
		local button = guiObject(rail:FindFirstChild(module))

		for _, row in report.rows do
			if button then
				local icon = guiObject(button:FindFirstChild("Icon"))
				if not icon then
					for _, child in button:GetChildren() do
						if child:IsA("GuiObject") and child:GetAttribute("PFXIconLogicalSize") then
							icon = child
							break
						end
					end
				end

				add(button, "icon", row, { icon = icon, filled = context.module == module })
			end

			if module == "Curves" and context.module == "Curves" then
				local id = if row.key == Definitions.Brightness.id
						or row.key == "LightInfluence"
						or row.key == "LightEmission"
					then Definitions.Color.id
					else row.key
				local tab, icon = tabs[id], icons[id]
				if tab then
					local options: DiffMark.Options = {
						filled = context.tab == id
							or (id == Definitions.Color.id and context.tab == Definitions.Brightness.id),
					}

					if icon and icon.Visible then
						options.icon = icon
					end

					add(tab, if options.icon then "icon" else "text", row, options)
				end
			end

			if module == context.module then
				local target = fields[row.target]
				if target then
					add(target.host, target.kind, row, target.options)
				end
			end
		end
	end

	return nextMarks
end

return Targets
