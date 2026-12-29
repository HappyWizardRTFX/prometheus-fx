--!strict
-- The headings between results.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Sections = {}

local sectionIcon: { [string]: string } = {
	Editor = "CurveTab",
	Emitter = "EmitterTab",
	Texture = "Texture",
	Theme = "ThemeTab",
	Panel = "Panel",
	Keys = "Keys",
	Mouse = "Mouse",
	Diagnostics = "Settings",
}

-- Creates the headings.
function Sections.create(search: Context.Context)
	local headers: { [string]: Context.SectionView } = {}
	search.headers = headers
	local function sectionHeader(page: string): Context.SectionView
		local existing = headers[page]
		if existing then
			return existing
		end

		local root = Gui.frame(search.results, {
			Name = "Section" .. page,
			Size = UDim2.new(1, -6, 0, 24),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 92,
		})

		local kind = sectionIcon[page]
		local icon = if kind == "Mouse"
			then Icons.mount(root, kind, Gui.colors.muted, 16)
			else Icons.mount(root, kind, Gui.colors.muted, 12)

		if kind == "Mouse" then
			Icons.scale(icon, 12 / 16)
		end

		icon.Position = UDim2.fromOffset(8, 13)
		local text = Helpers.sectionLabel[page]
		local labelPos = UDim2.fromOffset(20, 3)
		local labelSize = UDim2.fromOffset(Helpers.textWidth(text, 12, Enum.Font.GothamMedium) + 2, 20)
		local marks = Helpers.makeMarkPool(root, labelPos, labelSize, 92)

		local label = Gui.label(root, {
			Name = "Label",
			Text = text,
			Position = labelPos,
			Size = labelSize,
			TextSize = 12,
			Font = Enum.Font.GothamMedium,
			TextColor3 = Gui.colors.muted,
			ZIndex = 93,
		})

		local chip = Gui.frame(root, {
			Name = "Chip",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 26 + Helpers.textWidth(text, 12, Enum.Font.GothamMedium), 0.5, 1),
			Size = UDim2.fromOffset(60, 16),
			Visible = false,
			ZIndex = 93,
		})
		Gui.corner(chip, 4)

		local chipStroke = Gui.stroke(chip, Gui.tint("chipStroke", Tokens.colors.chipStroke))
		chipStroke.Name = "ChipStroke"

		local chipText = Gui.label(chip, {
			Name = "Text",
			Size = UDim2.fromScale(1, 1),
			TextSize = 10,
			Font = Enum.Font.GothamMedium,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 94,
		})

		local made: Context.SectionView = {
			root = root,
			icon = icon,
			label = label,
			marks = marks,
			chip = chip,
			chipText = chipText,
		}
		headers[page] = made

		return made
	end
	search.sectionHeader = sectionHeader

	local function paintSectionHeader(page: string, mode: string, text: string, tokens: { string })
		local made = sectionHeader(page)
		local light = search.prefs.themeMode == "Light"
		Helpers.renderMarks(made.marks, made.label, Helpers.sectionLabel[page], tokens)

		if mode == "current" then
			Icons.color(made.icon, Gui.colors.accent)
		elseif mode == "hidden" then
			Icons.color(made.icon, if light then Gui.colors.muted else Tokens.colors.nativeText)
		else
			Icons.color(made.icon, Gui.colors.muted)
		end

		made.chip.Visible = mode ~= "none"

		if mode == "none" then
			return
		end

		made.chipText.Text = text
		made.chip.Size = UDim2.fromOffset(Helpers.textWidth(text, 10, Enum.Font.GothamMedium) + 12, 16)
		local stroke = made.chip:FindFirstChild("ChipStroke") :: UIStroke

		if mode == "current" then
			Gui.paint(made.chip, "BackgroundColor3", Gui.tint("selection", Tokens.colors.chipOkBg))
			Gui.paint(stroke, "Color", Gui.tint("selStroke", Tokens.colors.chipOkStroke))
			made.chipText.TextColor3 = if light then Gui.colors.text else Tokens.colors.chipOkText
		else
			Gui.paint(made.chip, "BackgroundColor3", Gui.tint("panel", Tokens.colors.nativeFill))
			Gui.paint(stroke, "Color", Gui.tint("chipStroke", Tokens.colors.nativeStroke))
			made.chipText.TextColor3 = if light then Gui.colors.text else Tokens.colors.nativeText
		end
	end
	search.paintSectionHeader = paintSectionHeader
end

return Sections
