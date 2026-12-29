--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)

local Row = {}
local symbols: { [string]: string } = {
	SoloGlobal = "Solo",
	RestoreEmitters = "Eye",
	EmitSelection = "Emit",
	TogglePaths = "Paths",
	OpenQuickMenu = "FavoriteStar",
}

function Row.new(parent: ScrollingFrame, name: string, title: string)
	local row = Gui.frame(
		parent,
		{ Name = "KeyRow" .. name, BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 34), ZIndex = 92 }
	)

	local icon = symbols[name] or name
	if require(script.Parent.IconImage).has(icon, 16) then
		local glyph = Icons.mount(row, icon, Gui.colors.muted, 16)
		glyph.Position = UDim2.fromOffset(10, 17)
	end

	Gui.label(row, {
		Name = "Command",
		Text = title,
		TextSize = 11,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		Position = UDim2.fromOffset(23, 0),
		Size = UDim2.new(1, -178, 0, 34),
		ZIndex = 93,
	})

	local function button(id: string, right: number, width: number)
		return Gui.button(row, "", {
			Name = id,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -right, 0, 17),
			Size = UDim2.fromOffset(width, 26),
			TextSize = 10,
			ZIndex = 93,
		})
	end

	local bind = button("Bind" .. name, 28, 96)
	local value = Gui.label(bind, {
		Name = "Binding",
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		ZIndex = 94,
	})

	local reset, remove = button("Reset" .. name, 128, 24), button("Remove" .. name, 0, 24)
	local resetIcon = Icons.mount(reset, "ResetBinding", Gui.colors.text, 16)
	if resetIcon:GetAttribute("PFXIconFallback") then
		resetIcon:Destroy()
		reset.Text = "Reset"
	end

	local close = Icons.mount(remove, "Close", Gui.colors.text, 16)

	return {
		row = row,
		bind = bind,
		value = value,
		reset = reset,
		remove = remove,
		closeIcon = close,
	}
end

return Row
