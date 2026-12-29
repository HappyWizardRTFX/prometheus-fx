--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Tooltip = require(script.Parent.Tooltip)
local Layout = require(script.Parent.Parent.editor.RailLayout)

local Menu = {}

export type Ports = {
	read: () -> Layout.State,
	toggle: (string) -> boolean,
	restore: () -> boolean,
}

local icons: { [string]: string } = { Select = "SelectEmitters" }
function Menu.new(
	host: GuiObject,
	scope: Scope.Scope,
	input: Input.Input,
	ports: Ports,
	move: (Layout.State, number, number) -> boolean
)
	local shield = Gui.button(host, "", {
		Name = "RailColumnShield",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 103,
		Visible = false,
		BackgroundTransparency = 1,
		InputSink = Enum.InputSink.All,
		AutoButtonColor = false,
	})

	local root = Gui.frame(shield, {
		Name = "LeftColumnMenu",
		Size = UDim2.fromOffset(204, 278),
		ZIndex = 104,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Active = true,
		InputSink = Enum.InputSink.All,
		ClipsDescendants = true,
	})
	Gui.corner(root, 8)
	Gui.stroke(root, Gui.tint("border", Gui.colors.border))

	Gui.label(root, {
		Text = "Left column",
		Position = UDim2.fromOffset(10, 2),
		Size = UDim2.new(1, -20, 0, 28),
		TextColor3 = Gui.colors.muted,
		TextSize = 13,
		ZIndex = 105,
	})

	local scroll = Gui.scroller(root, {
		Position = UDim2.fromOffset(4, 32),
		Size = UDim2.new(1, -8, 1, -36),
		CanvasSize = UDim2.fromOffset(0, 244),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 105,
	})

	local rows: { TextButton } = {}
	local marks: { Frame } = {}
	local captions: { TextLabel } = {}
	local glyphs: { Frame } = {}
	local names: { string } = {}
	local pitch = 30

	local function caption(row: TextButton, text: string, size: number, reserved: number): TextLabel
		local label = Gui.label(row, {
			Name = "ColumnCaption",
			Text = text,
			Font = row.Font,
			TextSize = size,
			Position = UDim2.fromOffset(32, 0),
			Size = UDim2.new(1, -reserved, 1, 0),
			Interactable = false,
			ZIndex = row.ZIndex + 1,
		})
		label:SetAttribute("PFXPressPassThrough", true)

		return label
	end

	local function mount(row: TextButton, name: string): Frame
		local glyph = Icons.mount(row, name, Gui.colors.muted, 16)
		glyph.Name = "ColumnGlyph"
		glyph.AnchorPoint, glyph.Position = Vector2.new(0, 0.5), UDim2.new(0, 8, 0.5, 0)

		return glyph
	end

	local function redraw()
		local state = ports.read()
		for index, name in state.order do
			local row = rows[index]
			local shown = not table.find(state.hidden, name)
			marks[index].Visible = shown

			local previous = glyphs[index]
			local glyph: Frame

			if previous and names[index] == name then
				glyph = previous
			else
				if previous then
					previous:Destroy()
				end

				glyph = mount(row, icons[name] or name)
				glyphs[index] = glyph
				names[index] = name
			end

			captions[index].Text = name
			local image = glyph:FindFirstChildWhichIsA("ImageLabel", true)
			if image then
				image.ImageTransparency = if shown then 0 else 0.5
			end

			captions[index].TextTransparency = if shown then 0 else 0.5
		end
	end

	local drop = Gui.frame(scroll, {
		Name = "ColumnDropLine",
		Size = UDim2.new(1, -16, 0, 2),
		BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
		Visible = false,
		Interactable = false,
		ZIndex = 112,
	})

	local function close()
		shield.Visible = false

		if input.activeSurface == scroll then
			input:finish(true)
		end
	end

	for index = 1, #Layout.defaultOrder do
		local row = Gui.button(scroll, "", {
			Name = "ColumnItem" .. index,
			Position = UDim2.fromOffset(0, (index - 1) * pitch),
			Size = UDim2.new(1, 0, 0, 29),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 15,
			BackgroundTransparency = 1,
			ZIndex = 106,
		})
		captions[index] = caption(row, "", 15, 64)

		local mark = Icons.mount(row, "Check", Gui.colors.accent, 16)
		mark.AnchorPoint, mark.Position = Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0)
		rows[index], marks[index] = row, mark

		Tooltip.attach(
			row,
			"Left-bar button — Click to show or hide it · Drag up or down to change the order.",
			scope
		)
	end

	Gui.frame(scroll, {
		Position = UDim2.fromOffset(8, 211),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		ZIndex = 106,
		Interactable = false,
	})

	local reset = Gui.button(scroll, "", {
		Name = "RestoreColumn",
		Position = UDim2.fromOffset(0, 213),
		Size = UDim2.new(1, 0, 0, 30),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		ZIndex = 106,
	})
	caption(reset, "Restore default column", 14, 40)

	mount(reset, "ResetBinding")
	Tooltip.attach(
		reset,
		"Restore default column — Put all left-bar buttons back in their original order.",
		scope
	)

	local function press(event: InputObject): boolean
		if not shield.Visible or not input:inside(scroll) then
			return false
		end

		if input:pressConsumed(event) then
			return true
		end

		local left, right = Input.isButton(event, "Left"), Input.isButton(event, "Right")
		if (not left and not right) or input.active or input:modalBlocked(root) or input:modified(event) then
			return false
		end

		local restoring = input:inside(reset)
		local state = ports.read()
		local from: number? = nil

		if not restoring and left then
			for index, row in rows do
				if input:inside(row) then
					from = index
					break
				end
			end
		end

		if (not restoring and not from) or not input:claimPress(event) then
			return false
		end

		input:blockPress(event)

		if restoring then
			close()
			ports.restore()
			return true
		end

		local index = from :: number
		local start = input:position(scroll)
		local target = index
		local moved = false
		local function update(point: Vector2, dt: number)
			moved = true
			local height = Scale.logicalSize(scroll).Y
			local offset = Scale.canvasPosition(scroll).Y
			local step = if point.Y < 12 then -1 elseif point.Y > height - 12 then 1 else 0
			if dt > 0 and step ~= 0 then
				offset =
					math.clamp(offset + step * dt * 140, 0, math.max(0, scroll.CanvasSize.Y.Offset - height))
				Scale.setCanvasPosition(scroll, Vector2.new(0, offset))
			end

			target = math.clamp(math.floor((point.Y + offset) / pitch) + 1, 1, #rows)
			drop.Position = UDim2.fromOffset(8, (if target > index then target else target - 1) * pitch)
			drop.Visible = true
		end

		input:begin(event, scroll, function(point, _, dt)
			update(point, dt)
		end, function(cancelled)
			drop.Visible = false

			if cancelled or not shield.Visible or not input:inside(scroll) then
				return
			end

			local point = input:position(scroll)
			if moved or (point - start).Magnitude >= 4 then
				update(point, 0)
				drop.Visible = false
				move(state, index, target)
			elseif input:inside(rows[index]) then
				local displayed = ports.read().order[index]
				if displayed == state.order[index] then
					ports.toggle(displayed)
				end
			end

			redraw()
		end, true, nil, true)

		return true
	end

	for _, row in rows do
		scope:track(row.InputBegan:Connect(press))
	end

	scope:track(reset.InputBegan:Connect(press))
	scope:track(shield.InputBegan:Connect(function(event)
		if shield.Visible and Input.isPress(event.UserInputType) and not input:inside(root) then
			input:blockPress(event)
			close()
		end
	end))

	scope:track(input.widget.WindowFocusReleased:Connect(close))
	input:addModal(shield, root)
	scope:own(shield)

	return {
		open = function(point: Vector2)
			local size = Scale.logicalSize(host)
			local width, height =
				math.max(1, math.min(204, size.X - 8)), math.max(1, math.min(280, size.Y - 8))
			root.Size = UDim2.fromOffset(width, height)
			root.Position = UDim2.fromOffset(
				math.clamp(point.X + 2, 4, math.max(4, size.X - width - 4)),
				math.clamp(point.Y + 2, 4, math.max(4, size.Y - height - 4))
			)

			shield.Visible = true
			redraw()
		end,

		close = close,
		press = press,
		root = root,
		shield = shield,
	}
end

return Menu
