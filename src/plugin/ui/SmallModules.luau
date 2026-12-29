--!strict
local DesignTokens = require(script.Parent.DesignTokens)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local IconImage = require(script.Parent.IconImage)
local Input = require(script.Parent.InputAdapter)
local Scale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Rail = require(script.Parent.Parent.editor.RailLayout)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Theme = require(script.Parent.ThemeRegistry)
local Tooltip = require(script.Parent.Tooltip)

local Modules = {}
local rowHints: { [string]: string } = {
	Curves = "Curves — Shape how particles change over their life.",
	Emitter = "Emitter — Control how fast and when particles spawn.",
	Texture = "Texture — Pick the picture or flipbook each particle uses.",
	Solo = "Solo — Hide other effects so you can see this one.",
	Select = "Select — Pick emitters in Explorer quickly.",
	Paths = "Paths — Show guide lines where particles fly.",
	New = "New — Create a ready-made particle effect.",
}

local glyphs = {
	Curves = "Curves",
	Emitter = "Emitter",
	Texture = "Texture",
	Solo = "Solo",
	Select = "SelectEmitters",
	Paths = "Paths",
	New = "New",
}

function Modules.new(
	host: GuiBase2d,
	overlay: GuiObject,
	input: Input.Input,
	scope: Scope.Scope,
	invoke: (string, InputObject?) -> boolean
)
	local top = Gui.frame(host, {
		Name = "SmallTopBar",
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 0,
		Visible = false,
	})

	Gui.frame(top, {
		Name = "Divider",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
		Interactable = false,
		ZIndex = 5,
	})

	local button = Gui.button(top, "", {
		Name = "SmallModules",
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.fromOffset(34, 26),
		ZIndex = 5,
	})
	Gui.corner(button, 6)

	Tooltip.attach(
		button,
		"Switch view — Open Curves, Emitter, Texture, Solo, Select, Paths or New.",
		scope
	)

	local registry = Registry.of(button)
	if registry then
		registry:exclude(button, "Modules", "Helper")
	end

	local currentIcons: { [string]: Frame } = {}

	for _, name in Rail.primary do
		local icon = Icons.mount(button, glyphs[name], Gui.colors.text, 16)
		icon.AnchorPoint, icon.Position = Vector2.zero, UDim2.fromOffset(4, 5)
		currentIcons[name] = icon
	end

	local chevron = Icons.mount(button, "ChevronDown", Gui.colors.muted, 16)
	Icons.scale(chevron, 0.5)
	chevron.AnchorPoint, chevron.Position = Vector2.zero, UDim2.fromOffset(24, 9)

	local shield = Gui.frame(overlay, {
		Name = "SmallModulesShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Active = true,
		Visible = false,
		ZIndex = 57,
	})

	local menu = Gui.scroller(overlay, {
		Name = "SmallModulesMenu",
		Position = UDim2.fromOffset(3, 31),
		Size = UDim2.fromOffset(112, 6),
		ScrollBarThickness = 4,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ClipsDescendants = true,
		Visible = false,
		Active = true,
		ZIndex = 58,
	})

	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))
	input:addModal(shield, menu, scope)

	local function close(): boolean
		if not menu.Visible then
			return false
		end

		menu.Visible, shield.Visible = false, false
		return true
	end

	local rows: { [string]: { view: TextButton, stroke: UIStroke, icon: Frame } } = {}

	for _, name in Rail.defaultOrder do
		local row = Gui.button(menu, "", { Name = name, Size = UDim2.fromOffset(102, 18), ZIndex = 59 })
		Gui.corner(row, 3)
		local kind = glyphs[name]
		local icon = Icons.mount(row, kind, Gui.colors.muted, if IconImage.has(kind, 12) then 12 else 16)
		if icon.Size.X.Offset ~= 12 then
			Icons.scale(icon, 0.75)
		end

		icon.Position = UDim2.fromOffset(11, 9)
		Gui.label(row, {
			Text = name,
			TextSize = 10,
			Position = UDim2.fromOffset(23, 0),
			Size = UDim2.new(1, -24, 1, 0),
			ZIndex = 60,
		})

		rows[name] = {
			view = row,
			stroke = Gui.stroke(row, Gui.tint("selectedStroke", Gui.colors.accent)),
			icon = icon,
		}

		Tooltip.attach(row, rowHints[name] or name, scope)
		scope:track(row.Activated:Connect(function(event)
			if not menu.Visible or (event and input:pressConsumed(event)) then
				return
			end

			close()
			invoke(name, nil)
		end))

		scope:track(row.InputBegan:Connect(function(event)
			if menu.Visible and Input.isButton(event, "Right") and not input:isBlocked(event, row) then
				close()
				invoke(name, event)
			end
		end))
	end

	local function layout(
		active: boolean,
		module: string,
		order: Rail.State,
		solo: boolean,
		pathsOn: boolean?
	)
		top.Visible = active

		if not active then
			close()
			return
		end

		for name, icon in currentIcons do
			icon.Visible = name == module
		end

		local n = 0

		for _, name in order.order do
			local row = rows[name]
			row.view.Visible = not table.find(order.hidden, name)
			if row.view.Visible then
				row.view.Position = UDim2.fromOffset(3, 3 + n * 18)
				n += 1
				local selected = name == module
				local toggled = (name == "Paths" and pathsOn == true) or (name == "Solo" and solo)
				Gui.paint(
					row.view,
					"BackgroundColor3",
					if selected
						then Theme.highlight(row.view)
						elseif toggled then Gui.tint("selection", DesignTokens.colors.selFill)
						else Gui.tint("buttonFill", Gui.colors.button)
				)

				row.view.BackgroundTransparency = if selected then 0.8 elseif toggled then 0 else 1
				row.stroke.Enabled = selected
				Icons.color(row.icon, if selected or toggled then Gui.colors.accent else Gui.colors.muted)
			end
		end

		local content, available = n * 18 + 6, math.max(0, Scale.logicalSize(host).Y - 35)
		menu.Size, menu.CanvasSize =
			UDim2.fromOffset(112, math.min(content, available)), UDim2.fromOffset(0, content)
		menu.ScrollingEnabled = content > available
	end

	local function toggle(): boolean
		if close() then
			return true
		end

		if not top.Visible or input:modalBlocked(button) then
			return false
		end

		menu.Visible, shield.Visible = true, true
		Scale.setCanvasPosition(menu, Vector2.zero)
		return true
	end

	scope:track(button.Activated:Connect(toggle))
	scope:track(shield.InputBegan:Connect(function(event)
		if menu.Visible and Input.isPress(event.UserInputType) and not input:inside(menu) then
			input:blockPress(event)
			close()
		end
	end))

	return {
		root = top,
		button = button,
		menu = menu,
		rows = rows,
		close = close,
		toggle = toggle,
		layout = layout,
	}
end

return Modules
