--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Fit = require(script.Parent.PresetRowFit)
local Scale = require(script.Parent.PanelScale)

local Overflow = {}
function Overflow.controls(
	root: GuiObject,
	tools: GuiObject,
	buttonName: string,
	shieldName: string,
	menuName: string
)
	local button = Gui.button(
		tools,
		"",
		{ Name = buttonName, Size = UDim2.fromOffset(28, 28), Visible = false, ZIndex = 5 }
	)
	Icons.mount(button, "More", Gui.colors.text, 16)

	local shield = Gui.button(root, "", {
		Name = shieldName,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		AutoButtonColor = false,
		ZIndex = 64,
		InputSink = Enum.InputSink.All,
	})

	local menu = Gui.frame(shield, {
		Name = menuName,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		ClipsDescendants = true,
		ZIndex = 65,
	})
	Gui.corner(menu, 5)

	local rareRoot = Gui.frame(menu, {
		Name = "RareTools",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(4, 3),
		Size = UDim2.new(1, -8, 0, 28),
		ZIndex = 66,
	})

	local rareFlow = Instance.new("UIGridLayout")
	rareFlow.CellSize, rareFlow.CellPadding = UDim2.fromOffset(28, 28), UDim2.fromOffset(3, 3)
	rareFlow.SortOrder, rareFlow.Parent = Enum.SortOrder.LayoutOrder, rareRoot

	return button, shield, menu, rareRoot, rareFlow
end

function Overflow.new(
	root: Frame,
	toolbar: Frame,
	tools: Frame,
	presets: ScrollingFrame,
	templates: { TextButton },
	empty: Frame,
	rare: { TextButton },
	scope: Scope.Scope
)
	local button, shield, menu, rareRoot, rareFlow =
		Overflow.controls(root, tools, "MoreTools", "CurveToolsShield", "MoreMenu")
	button:SetAttribute("Hint", "More tools and curve presets")

	local presetsMore = Gui.button(toolbar, "", {
		Name = "PresetsMore",
		Size = UDim2.fromOffset(24, 24),
		Visible = false,
		ZIndex = 5,
	})
	Icons.mount(presetsMore, "More", Gui.colors.muted, 16)

	local moreStroke = Gui.stroke(presetsMore, Gui.tint("accent", Gui.colors.accent), 1)
	moreStroke.Enabled = false
	local row: Fit.Row = { wrapped = false, visible = 0, hidden = 0, width = 0, count = 0 }
	local compact, color, usable = false, false, false
	local opened: string? = nil
	local width, rowY = 1, 8
	local smallTools: { TextButton }? = nil
	local smallAnchor: TextButton? = nil
	local bound = false
	local popupLift = 66

	local originalZ: { [GuiObject]: number } = setmetatable({}, { __mode = "k" }) :: any
	local function lift(tree: GuiObject, on: boolean)
		if not on and originalZ[tree] == nil then
			return
		end

		local nodes = tree:GetDescendants()

		local function remember(node: Instance)
			if not node:IsA("GuiObject") or originalZ[node] ~= nil then
				return
			end

			local base = node.ZIndex
			local ancestor = node.Parent

			-- Icons and feedback added while open take the current layer of
			-- their owner. Recover their base relative to that raised owner.
			while ancestor and ancestor ~= tree.Parent do
				if ancestor:IsA("GuiObject") then
					local saved = originalZ[ancestor]
					if saved ~= nil and ancestor.ZIndex == saved + popupLift then
						if base >= ancestor.ZIndex then
							base -= popupLift
						end

						break
					end
				end

				ancestor = ancestor.Parent
			end

			originalZ[node] = base
		end

		-- ButtonFeedback can raise children synchronously when a button moves.
		-- Record the whole subtree before changing any ancestor's layer.
		remember(tree)

		for _, node in nodes do
			remember(node)
		end

		local function apply(node: Instance)
			if node:IsA("GuiObject") then
				local base = originalZ[node]
				if base ~= nil then
					node.ZIndex = base + (if on then popupLift else 0)

					if not on then
						originalZ[node] = nil
					end
				end
			end
		end

		apply(tree)

		for _, node in nodes do
			apply(node)
		end
	end

	local function paint()
		local liveRare: { TextButton } = smallTools or rare
		local w = math.max(1, width - 20)
		local rareCount = 0

		for _, item in liveRare do
			if item.Visible then
				rareCount += 1
			end
		end

		local rareColumns = math.max(1, math.floor((w - 5) / 31))
		local rareHeight = math.max(0, math.ceil(rareCount / rareColumns) * 31 - 3)
		rareFlow.FillDirectionMaxCells = rareColumns
		rareRoot.Size = UDim2.new(1, -8, 0, rareHeight)

		local hasMore = not color and usable and row.visible > 0 and row.hidden > 0
		local grid = hasMore and opened == "presets"
		shield.Visible, menu.Visible = opened ~= nil, opened ~= nil
		rareRoot.Visible = opened == "tools"
		menu.Position, menu.Size = UDim2.fromOffset(10, 39), UDim2.fromOffset(w, rareHeight + 6)
		presets.Visible = (not smallAnchor or grid) and not color and usable and row.visible > 0

		presetsMore.Visible, moreStroke.Enabled = hasMore and not smallAnchor, grid
		local pitch, inset = Fit.pitch, if grid then Fit.inset else row.inset or Fit.inset
		local columns = math.max(1, row.visible)
		local rows = math.floor(#templates / columns) + 1
		local x = inset + columns * pitch + 1

		presetsMore.Parent = if grid then menu else toolbar
		presetsMore.Position = UDim2.fromOffset(if grid then x - 6 else x, if grid then 5 else rowY + 1)
		presetsMore.ZIndex = if grid then menu.ZIndex + 1 else 5
		presets.Parent = if grid then menu else toolbar

		local tail = if hasMore or row.count == 0
			then 0
			else math.clamp(row.width - columns * pitch - 1, 0, 24)

		local viewport = if row.count == 0 then 0 else pitch

		if grid then
			local y = if smallAnchor
				then math.max(
					0,
					math.min(Scale.logicalPosition(smallAnchor, root).Y + 22, Scale.logicalSize(root).Y - 38)
				)
				else rowY - 4
			local available = Scale.logicalSize(root).Y - (if smallAnchor then y else rowY) - 8
			viewport = math.min(rows, 5, math.max(1, math.floor(available / pitch))) * pitch
			menu.Position, menu.Size =
				UDim2.fromOffset(6, y),
				UDim2.fromOffset(
					if smallAnchor then columns * pitch + 8 else (columns + 1) * pitch + 8,
					viewport + 8
				)

			presets.Position, presets.Size =
				UDim2.fromOffset(4, 4), UDim2.fromOffset(columns * pitch + 4, viewport)
		else
			presets.Position, presets.Size =
				UDim2.fromOffset(inset, rowY), UDim2.fromOffset(columns * pitch + tail, viewport)
			Scale.setCanvasPosition(presets, Vector2.zero)
		end

		presets.CanvasSize = UDim2.fromOffset(0, if grid then rows * pitch else viewport)
		presets:SetAttribute("Columns", columns)
		presets:SetAttribute("Pitch", pitch)

		for i, preset in templates do
			preset.Visible = grid or i <= row.visible
			preset.Position =
				UDim2.fromOffset(((i - 1) % columns) * pitch + 1, math.floor((i - 1) / columns) * pitch + 1)
		end

		empty.Visible = grid or tail > 0
		empty.Size = UDim2.fromOffset(if grid then 24 else tail, 24)
		empty.Position = if grid
			then UDim2.fromOffset((#templates % columns) * pitch + 1, (rows - 1) * pitch + 1)
			else UDim2.fromOffset(columns * pitch, 1)

		lift(presets, grid)

		for _, item in liveRare do
			lift(item, opened == "tools")
		end

		if smallAnchor and opened == "tools" then
			local y = Scale.logicalPosition(button, root).Y + 22
			menu.Position =
				UDim2.fromOffset(4, math.clamp(y, 0, math.max(0, Scale.logicalSize(root).Y - rareHeight - 6)))
		end
	end

	local function close()
		if not opened then
			return
		end

		opened = nil
		paint()
	end

	local function toggle(kind: string): boolean
		if
			(kind == "presets" and (color or not usable or row.visible == 0 or row.hidden <= 0))
			or (kind == "tools" and not compact)
		then
			return false
		end

		opened = if opened == kind then nil else kind
		paint()
		return true
	end

	local function layout(
		nextWidth: number,
		nextCompact: boolean,
		nextColor: boolean,
		nextUsable: boolean,
		fit: Fit.Row,
		top: number,
		nextSmallTools: { TextButton }?,
		anchor: TextButton?
	)
		if
			compact ~= nextCompact
			or color ~= nextColor
			or usable ~= nextUsable
			or row.visible ~= fit.visible
			or row.count ~= fit.count
			or rowY ~= top
			or smallAnchor ~= anchor
		then
			opened = nil
		end

		width, compact, color, usable, row, rowY = nextWidth, nextCompact, nextColor, nextUsable, fit, top

		if smallTools then
			for _, item in smallTools do
				if not nextSmallTools or not table.find(nextSmallTools, item) then
					lift(item, false)
					item.Parent = tools
				end
			end
		end

		for _, item in rare do
			if not nextSmallTools or not table.find(nextSmallTools, item) then
				item.Parent = tools
			end
		end

		smallTools, smallAnchor = nextSmallTools, anchor
		local liveRare: { TextButton } = nextSmallTools or rare
		for index, item in liveRare do
			item.Parent = if compact then rareRoot else tools

			if compact then
				item.LayoutOrder = index
			end

			item.Visible = usable and (item.Name ~= "ResetColor" or color)
		end

		button.Visible = compact
		paint()
	end

	scope:track(shield.Activated:Connect(close))
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			close()
		end
	end))

	return {
		button = button,
		presetsMore = presetsMore,
		menu = menu,
		shield = shield,

		toggle = function()
			return toggle("tools")
		end,

		togglePresets = function()
			return toggle("presets")
		end,

		close = close,
		layout = layout,

		bind = function(input: Input.Input)
			if not bound then
				input:addModal(shield, menu)
				bound = true
			end
		end,
	}
end

return Overflow
