--!strict
-- Creates the parts of one row.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens).colors
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local RowParts = {}

-- Creates the functions that build a row.
function RowParts.create(card: Context.Context)
	local function chip(holder: Instance, name: string, icon: string, color: Color3): Context.Chip
		local frame = Gui.frame(holder, {
			Name = name,
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Helpers.segBg,
		})
		Gui.corner(frame, 11)

		local layout = Instance.new("UIListLayout")
		layout.FillDirection, layout.VerticalAlignment =
			Enum.FillDirection.Horizontal, Enum.VerticalAlignment.Center
		layout.Padding, layout.SortOrder = UDim.new(0, 4), Enum.SortOrder.LayoutOrder
		layout.Parent = frame

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight, pad.Parent = UDim.new(0, 6), UDim.new(0, 8), frame
		local mark = Icons.mount(frame, icon, color, 12)
		mark.LayoutOrder = 1

		local label = Gui.label(frame, {
			Name = "Value",
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 11,
			Font = Enum.Font.Code,
			LayoutOrder = 2,
		})

		return { frame = frame, label = label }
	end

	local function rawRow(index: number): Context.RowView
		local frame = Gui.button(card.list, "", {
			Name = "Row" .. index,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = Helpers.rowHover,
			BackgroundTransparency = 1,
			AutoButtonColor = false,
		})
		Gui.corner(frame, 6)

		local selectionStroke = Gui.stroke(frame, Gui.tint("selectedStroke", Tokens.selStroke), 1)
		selectionStroke.Enabled = false

		local eye = Gui.button(frame, "", {
			Name = "Solo",
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.fromOffset(26, 26),
			BackgroundColor3 = Gui.tint("selection", Tokens.selFill),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = frame.ZIndex + 2,
		})
		local registry = Registry.of(eye)

		if registry then
			registry:exclude(eye, "Solo emitter", "EmitterTrack")
		end

		Gui.corner(eye, 6)
		local eyeStroke = Gui.stroke(eye, Gui.tint("selStroke", Tokens.selStroke, nil, true))
		eyeStroke.Enabled = false

		local eyeOn = Icons.mount(eye, "Eye", Gui.colors.muted, 16)
		local eyeOff = Icons.mount(eye, "EyeOff", Gui.colors.dim, 16)

		local name = Gui.label(frame, {
			Name = "EmitterName",
			Position = UDim2.fromOffset(34, 0),
			Size = UDim2.new(1, -64, 1, 0),
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			RichText = false,
		})

		local namePad = Instance.new("UIPadding")
		namePad.PaddingLeft, namePad.PaddingRight, namePad.Parent = UDim.new(0, 6), UDim.new(0, 6), name

		local chips = Gui.frame(frame, {
			Name = "Chips",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -26, 0.5, 0),
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
		})

		local layout = Instance.new("UIListLayout")
		layout.FillDirection, layout.VerticalAlignment =
			Enum.FillDirection.Horizontal, Enum.VerticalAlignment.Center
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		layout.Padding, layout.SortOrder = UDim.new(0, 4), Enum.SortOrder.LayoutOrder
		layout.Parent = chips

		local roblox = Gui.frame(chips, {
			Name = "Roblox",
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Helpers.tagBg,
			LayoutOrder = 1,
		})
		Gui.corner(roblox, 10)

		local tagPad = Instance.new("UIPadding")
		tagPad.PaddingLeft, tagPad.PaddingRight, tagPad.Parent = UDim.new(0, 8), UDim.new(0, 8), roblox

		Gui.label(roblox, {
			Name = "Text",
			Text = "Roblox",
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 10,
			Font = Enum.Font.GothamBold,
			TextColor3 = Gui.colors.groupCaption,
		})

		local stream = chip(chips, "Stream", "ModeStream", Gui.colors.accent)
		stream.frame.LayoutOrder = 2
		local burst = chip(chips, "Burst", "ModeBurst", Gui.colors.curve)
		burst.frame.LayoutOrder = 3

		local arrow = Gui.frame(frame, {
			Name = "Chevron",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(14, 14),
			BackgroundTransparency = 1,
		})
		local right = Icons.mount(arrow, "ChevronRight", Gui.colors.dim, 14)
		local down = Icons.mount(arrow, "ChevronDown", Gui.colors.muted, 14)

		return {
			frame = frame,
			eye = eye,
			eyeStroke = eyeStroke,
			selectionStroke = selectionStroke,
			eyeOn = eyeOn,
			eyeOff = eyeOff,
			name = name,
			chips = chips,
			roblox = roblox,
			stream = stream,
			burst = burst,
			right = right,
			down = down,
		}
	end
	card.rawRow = rawRow
end

return RowParts
