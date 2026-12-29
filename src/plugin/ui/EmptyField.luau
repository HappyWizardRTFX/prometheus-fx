--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local PanelScale = require(script.Parent.PanelScale)
local SteadyCenter = require(script.Parent.SteadyCenter)
local Tokens = require(script.Parent.DesignTokens)

local Empty = {}

export type Variant = "Curves" | "Texture" | "Emitter"

export type Options = {
	variant: Variant?,
	icon: string?,
}

function Empty.new(parent: GuiObject, options: Options?)
	local variant: Variant = if options and options.variant then options.variant else "Curves"
	local iconKind = if options and options.icon
		then options.icon
		elseif variant == "Texture" then "Texture"
		elseif variant == "Emitter" then "Emitter"
		else "Curves"

	local isTexture = variant == "Texture"
	local isEmitter = variant == "Emitter"

	local root = Gui.frame(parent, {
		Name = "EmptyState",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		BackgroundTransparency = if isTexture then 1 else 0,
		ZIndex = 12,
		Visible = false,
	})

	if isTexture then
		Gui.stroke(root, Gui.tint("border", Gui.colors.border), 1)
	elseif isEmitter then
		Gui.corner(root, 6)
		Gui.stroke(root, Gui.tint("border", Gui.colors.border), 1)

		for i = 1, 3 do
			local lane = Gui.frame(root, {
				Name = "TrackLane" .. i,
				Position = UDim2.new(0, 10, 0.10 + (i - 1) * 0.28, 0),
				Size = UDim2.new(1, -20, 0.22, 0),
				BackgroundColor3 = Gui.tint("streamBlockBg", Tokens.colors.streamBlockBg),
				BackgroundTransparency = 0.35,
				Interactable = false,
				ZIndex = 12,
			})
			Gui.corner(lane, 5)

			local laneStroke =
				Gui.stroke(lane, Gui.tint("streamBlockStroke", Tokens.colors.streamBlockStroke), 1)
			laneStroke.Transparency = 0.45
		end
	else
		for i = 1, 9 do
			for _, vertical in { true, false } do
				Gui.frame(root, {
					Name = "GridLine",
					Position = if vertical then UDim2.fromScale(i / 10, 0) else UDim2.fromScale(0, i / 10),
					Size = if vertical then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1),
					BackgroundColor3 = Gui.tint("grid", Gui.colors.grid),
					BackgroundTransparency = 0.55,
					ZIndex = 12,
				})
			end
		end
	end

	local group = Gui.frame(root, {
		Name = "Message",
		Size = UDim2.fromOffset(136, 72),
		BackgroundTransparency = 1,
		ZIndex = 13,
	})

	local tile = Gui.frame(group, {
		Name = "Tile",
		Position = UDim2.new(0.5, -20, 0, 0),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = Gui.tint("selection", Tokens.colors.selFill),
		ZIndex = 14,
	})
	Gui.corner(tile, 8)
	Gui.stroke(tile, Gui.tint("selStroke", Tokens.colors.selStroke), 1)

	Icons.mount(tile, iconKind, Gui.colors.accent, 24)

	local label = Gui.label(group, {
		Name = "Caption",
		Text = "Select an emitter",
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 0,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 14,
	})
	Gui.corner(label, 13)
	Gui.stroke(label, Gui.tint("border", Gui.colors.border), 1)

	local compact = false
	local function fitHeight()
		local h = PanelScale.logicalSize(root).Y
		compact = h > 0 and h < 84
		tile.Visible = not compact
		group.Size = UDim2.fromOffset(136, if compact then 26 else 72)
		label.Position = UDim2.fromOffset(0, if compact then 0 else 46)
	end

	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHeight)
	fitHeight()
	SteadyCenter.attach(root, group, function()
		return if compact then 0.5 else 0.47
	end)

	return root, label
end

return Empty
