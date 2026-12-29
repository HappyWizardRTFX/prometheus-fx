--!strict
-- The frames, buttons and labels of the menu.
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Parts = {}

-- Creates the button, the window and its header.
function Parts.create(menu: Context.Context)
	local widget = menu.widget
	local anchor = menu.anchor

	menu.model = menu.config.model
	local host: GuiBase2d = if type(widget) == "table" then (widget :: any).container else widget
	menu.host = host

	if anchor then
		menu.button = anchor
	else
		local group = Gui.frame(menu.rail, {
			Name = "EffectActions",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 8, 1, -28),
			Size = UDim2.fromOffset(28, 28),
		})
		menu.button = Gui.button(group, "", { Name = "CreateEffect", Size = UDim2.fromOffset(28, 28) })
		menu.button:SetAttribute("PFXOwnHoverStroke", true)
	end

	local glyphs: { [string]: Frame } = {}
	menu.glyphs = glyphs

	for _, option in menu.options do
		-- New is the approved compact alias of CreateEmitter, at its exact master size.
		local kind = if anchor and option.kind == "Emitter" then "New" else "Create" .. option.kind
		glyphs[option.kind] = Icons.mount(menu.button, kind, Gui.colors.muted, 16)

		if anchor then
			-- Launcher card button: icon on the left, caption after it.
			glyphs[option.kind].Position = UDim2.new(0, 18, 0.5, 0)
		end
	end

	menu.hint(
		menu.button,
		"New effect · LMB: menu · RMB: hold, drag, release on a preset · MMB: last preset"
	)

	local shield = Gui.button(host, "", {
		Name = "EffectMenuShield",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 74,
		AutoButtonColor = false,
		Active = true,
		Selectable = false,
	})
	menu.shield = shield

	-- One modal domain includes both siblings: the main list and its row submenu.
	local overlay = Gui.frame(host, {
		Name = "EffectPresetOverlay",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = 75,
		Active = false,
	})
	menu.overlay = overlay

	local frame = Gui.frame(overlay, {
		Name = "CreateEffectMenu",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		ZIndex = 75,
		Active = true,
		ClipsDescendants = true,
	})
	menu.frame = frame
	Gui.corner(frame, 6)

	menu.frameStroke = Gui.stroke(frame, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	menu.input:addModal(shield, overlay)

	local body = Gui.scroller(frame, {
		Name = "PresetMenuContent",
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 75,
		Active = true,
	})
	menu.body = body

	local header = Gui.frame(body, {
		Name = "PresetHeader",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(230, 24),
		ZIndex = 76,
	})
	menu.header = header

	local title = Gui.frame(
		header,
		{ Name = "PresetsTitle", BackgroundTransparency = 1, Size = UDim2.fromOffset(90, 24), ZIndex = 76 }
	)
	menu.title = title

	local advance = 0

	for index = 1, #"PRESETS" do
		local letter = string.sub("PRESETS", index, index)
		local width = TextService:GetTextSize(letter, 10, Enum.Font.Gotham, Vector2.new(100, 24)).X
		Gui.label(title, {
			Name = "Letter" .. index,
			Text = letter,
			Font = Enum.Font.Gotham,
			TextSize = 10,
			TextColor3 = Gui.colors.muted,
			ZIndex = 76,
			Position = UDim2.fromOffset(advance, 0),
			Size = UDim2.fromOffset(width + 1, 24),
		})

		advance += width + 8 * 0.08
	end

	local search = Gui.textbox(header, {
		Name = "SearchPresets",
		Text = "",
		PlaceholderText = "Search presets",
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = false,
		ZIndex = 76,
		Visible = false,
		ClearTextOnFocus = false,
	})
	menu.search = search

	Helpers.corner(search, 4)
	local searchPad = Instance.new("UIPadding")
	searchPad.PaddingLeft, searchPad.PaddingRight, searchPad.Parent = UDim.new(0, 6), UDim.new(0, 6), search

	local plus = Gui.button(header, "", {
		Name = "SaveEmitterPreset",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 77,
		AutoButtonColor = false,
	})
	menu.plus = plus
	Helpers.corner(plus, 4)

	local plusVisual = Gui.frame(plus, {
		Name = "ButtonVisual",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		BackgroundColor3 = Gui.tint("presetQuietPlusHover", Tokens.presets.quietPlusHover),
		ZIndex = 77,
	})
	menu.plusVisual = plusVisual
	Gui.corner(plusVisual, 4)

	menu.plusIcon = Icons.mount(plus, "Plus", Tokens.presets.quietPlus, 14)
end

-- Creates the list and the texts around it.
function Parts.createList(menu: Context.Context)
	local body = menu.body

	local list = Gui.scroller(body, {
		Name = "EffectPresetList",
		ZIndex = 76,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3,
		ClipsDescendants = true,
		Active = true,
	})
	menu.list = list

	menu.empty = Gui.label(list, {
		Name = "NoPresetsFound",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		RichText = false,
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -12, 0, 24),
		ZIndex = 76,
		TextColor3 = Gui.colors.muted,
		Visible = false,
	})

	menu.firstHint = Gui.label(body, {
		Name = "FirstPresetHint",
		Text = "Press + to save the emitter you are editing.",
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = 76,
		Visible = false,
	})

	-- Public notice remains the same error surface used by toolbar creation.
	menu.notice = Gui.label(body, {
		Name = "CreationNotice",
		Text = "",
		TextSize = 10,
		TextColor3 = Tokens.colors.statusText,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		RichText = false,
		ZIndex = 76,
		Visible = false,
	})

	menu.divider = Gui.frame(body, {
		Name = "PresetStructureDivider",
		BackgroundColor3 = Gui.tint("menuDivider", Tokens.colors.menuDivider),
		ZIndex = 76,
	})

	menu.caption = Gui.label(body, {
		Name = "CreationStructureCaption",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		RichText = false,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = 76,
		TextColor3 = Gui.colors.text,
	})

	menu.captionPrefix = Gui.label(body, {
		Name = "CreationStructurePrefix",
		Text = "Creates:",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		ZIndex = 76,
	})
end

return Parts
