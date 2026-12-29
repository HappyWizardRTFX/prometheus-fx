--!strict
-- Creates one row of the menu.
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.ThemeTokens)
local Colors = require(script.Parent.Parent.DesignTokens).colors
local Icons = require(script.Parent.Parent.Icons)
local GradientSwatch = require(script.Parent.Parent.GradientSwatch)
local IconImage = require(script.Parent.Parent.IconImage)
local Scope = require(script.Parent.Parent.Scope)
local Input = require(script.Parent.Parent.InputAdapter)
local Scale = require(script.Parent.Parent.PanelScale)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Rows = {}

-- The gradient, texture or icon at the left end.
local function drawPicture(button: TextButton, data: any, allowed: boolean, checked: boolean, depth: number)
	if data.gradientThumbnail then
		local preview = Gui.frame(button, {
			Name = "GradientThumbnail",
			Size = UDim2.fromOffset(16, 16),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(16, 15),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Interactable = false,
			ZIndex = depth + 1,
		})
		GradientSwatch.draw(preview, data.gradientThumbnail)

		local mask = Gui.frame(preview, {
			Name = "RoundedEdge",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Interactable = false,
			ZIndex = depth + 3,
		})
		Gui.corner(mask, 4)

		local rim = Gui.stroke(mask, Gui.tint("panel", Gui.colors.panel), 4)
		rim.BorderStrokePosition = Enum.BorderStrokePosition.Outer
	elseif data.thumbnail then
		local thumbnail = Instance.new("ImageLabel")
		thumbnail.Name = "TextureThumbnail"
		thumbnail.BackgroundTransparency = 1
		thumbnail.AnchorPoint = Vector2.new(0.5, 0.5)
		thumbnail.Position = UDim2.fromOffset(16, 15)
		thumbnail.Size = UDim2.fromOffset(16, 16)
		thumbnail.ScaleType = Enum.ScaleType.Fit
		thumbnail.Interactable = false
		thumbnail.ZIndex = depth + 1
		thumbnail.Image = data.thumbnail
		thumbnail.ImageColor3 = data.thumbnailTint or Gui.colors.white
		thumbnail.Parent = button
	elseif data.icon and IconImage.has(data.icon, 16) then
		local icon = Icons.mount(
			button,
			data.icon,
			if data.icon == "FavoriteStarFilled"
				then Colors.statusText
				elseif data.icon == "FavoriteStar" then Tokens.quickFavorites.star
				elseif allowed and (checked or data.current) then Gui.colors.accent
				else Gui.colors.muted,
			16
		)
		icon.Position = UDim2.fromOffset(16, 15)
		local image = icon:FindFirstChildWhichIsA("ImageLabel", true)

		if image and not allowed then
			image.ImageTransparency = 0.38
		end
	end
end

-- The arrow, checkbox or dot at the right end. Returns where the text may end.
local function drawMark(button: TextButton, data: any, checked: boolean, endX: number, depth: number): number
	if data.submenu or (data.command and data.command.numberEdit) then
		local arrow = Icons.mount(button, "ChevronRight", Gui.colors.muted, 16)
		arrow.Position = UDim2.fromOffset(endX - 8, 15)
		endX -= 20
	elseif data.command and data.command.kind == "toggle" then
		local box = Gui.frame(button, {
			Name = "Checkbox",
			Position = UDim2.fromOffset(endX - 14, 8),
			Size = UDim2.fromOffset(14, 14),
			ZIndex = depth + 1,
			BackgroundTransparency = if checked then 0 else 1,
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
		})
		Gui.corner(box, 3)

		if checked then
			Icons.mount(box, "Check", Colors.primaryText, 14)
		else
			Gui.stroke(box, Gui.tint("border", Tokens.quickFavorites.outline), 1.5)
		end

		endX -= 20
	elseif data.current then
		local dot = Gui.frame(button, {
			Name = "Current",
			Position = UDim2.fromOffset(endX - 6, 12),
			Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			ZIndex = depth + 1,
			Interactable = false,
		})
		Gui.corner(dot, 3)

		endX -= 16
	end

	return endX
end

-- Runs the command only when the press also started on this row.
local function connectClick(
	quick: Context.Context,
	button: TextButton,
	container: GuiObject,
	own: Scope.Scope,
	data: any,
	run: () -> (),
	hover: (() -> ())?
)
	local pressedEpoch = setmetatable({}, { __mode = "k" })
	own:track(button.InputBegan:Connect(function(event)
		if quick.opened and button.Parent == container and Input.isButton(event, "Left") then
			pressedEpoch[event] = quick.openEpoch
		end
	end))

	own:track(button.MouseEnter:Connect(function()
		button.BackgroundTransparency = 0

		if hover then
			hover()
		end
	end))

	own:track(button.MouseLeave:Connect(function()
		button.BackgroundTransparency = if data.selected then 0 else 1
		quick.cancelChoiceTimer()
	end))

	own:track(button.Activated:Connect(function(event)
		if
			quick.opened
			and button.Parent == container
			and (
				not event
				or (
					Input.isButton(event, "Left")
					and not quick.input:pressConsumed(event)
					and pressedEpoch[event] == quick.openEpoch
				)
			)
		then
			run()
		end
	end))
end

-- Drags the row to another place. Without a drag this is a click.
local function beginMove(
	quick: Context.Context,
	button: TextButton,
	container: GuiObject,
	event: InputObject,
	data: any,
	plain: boolean,
	reorder: boolean,
	allowed: boolean,
	run: () -> ()
)
	local input = quick.input
	local model = quick.model
	local body = quick.body

	local before, sourceIndex, destination = model.raw, data.index, data.index
	local moved = false

	local marker = Gui.frame(body, {
		Name = "DropLine",
		Visible = false,
		Interactable = false,
		ZIndex = 140,
		Size = UDim2.new(1, -8, 0, 2),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
	})

	input:begin(event, body, function(point)
		moved = true

		if not reorder or model.readOnly or #quick.rows == 0 then
			return
		end

		local target = math.clamp(
			1 + math.floor((point.Y + Scale.canvasPosition(body).Y) / Helpers.rowHeight),
			1,
			#quick.rows
		)
		local targetRow = quick.rows[target]
		destination = if targetRow then targetRow.index else sourceIndex
		marker.Position, marker.Visible =
			UDim2.fromOffset(4, (target - 1) * Helpers.rowHeight), destination ~= sourceIndex
	end, function(cancelled)
		marker:Destroy()

		if not cancelled and quick.opened and before == model.raw then
			if moved and reorder and not model.readOnly then
				model:move(sourceIndex, destination)
				quick.redraw()
			elseif
				not moved
				and plain
				and allowed
				and button.Parent == container
				and input:inside(button)
			then
				run()
			end
		end
	end, true)
end

-- Creates row.
function Rows.create(quick: Context.Context)
	local input = quick.input
	local ports = quick.ports
	local registry = quick.registry
	local handlers = quick.handlers

	local function row(
		container: GuiObject,
		own: Scope.Scope,
		width: number,
		y: number,
		data: any,
		run: () -> (),
		right: ((TextButton) -> ())?,
		hover: (() -> ())?
	): TextButton
		local allowed = data.allowed ~= false
		local owner = container.Parent
		local depth = (if owner and owner:IsA("GuiObject") then owner.ZIndex else container.ZIndex) + 3
		local button = Gui.button(container, "", {
			Name = "CommandRow",
			Size = UDim2.fromOffset(width, Helpers.rowHeight),
			Position = UDim2.fromOffset(0, y),
			BackgroundTransparency = if data.selected then 0 else 1,
			BackgroundColor3 = Gui.tint("buttonFill", Tokens.quickFavorites.rowHover),
			Active = allowed,
			ZIndex = depth,
		})
		own:own(button)

		local corner = button:FindFirstChildWhichIsA("UICorner")
		if corner then
			corner.CornerRadius = UDim.new(0, 5)
		end

		if data.id and registry.commands[data.id] then
			registry:bind(button, data.id, data.value)
		end

		local left = if data.icon or not data.plain then 34 else 8
		local checked = data.command
			and data.command.kind == "toggle"
			and data.command.value
			and data.command.value(registry.context()) == true

		drawPicture(button, data, allowed, checked, depth)

		local key = if allowed then quick.keyText(data.command) else data.reason or ""
		local endX = width - 10

		endX = drawMark(button, data, checked, endX, depth)

		if key ~= "" then
			local maximum = math.floor(width * 0.37)
			local labelWidth =
				math.min(maximum, math.ceil(Helpers.textWidth(key, if allowed then 13 else 12)) + 1)
			Gui.label(button, {
				Text = key,
				Font = Enum.Font.GothamMedium,
				TextSize = if allowed then 13 else 12,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(endX - labelWidth, 0),
				Size = UDim2.fromOffset(labelWidth, Helpers.rowHeight),
				ZIndex = depth + 1,
				TextColor3 = if allowed then Tokens.quickFavorites.title else Tokens.quickFavorites.reason,
			})

			endX -= labelWidth + (if allowed then 28 else 12)
		end

		local preset = data.target and data.target.kind == "EffectPreset"
		Gui.label(button, {
			Name = "Label",
			TextTruncate = if preset then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None,
			Text = data.title,
			Font = Enum.Font.GothamMedium,
			TextSize = 15,
			Position = UDim2.fromOffset(left, 0),
			Size = UDim2.fromOffset(math.max(0, endX - left), Helpers.rowHeight),
			ZIndex = depth + 1,
			TextTransparency = if allowed then 0 else 0.38,
			TextColor3 = Tokens.quickFavorites.text,
		})

		if data.reason then
			ports.hint(button, data.reason, own)
		elseif data.id and registry.commands[data.id] and registry.commands[data.id].hint then
			ports.hint(button, registry.commands[data.id].hint :: string, own)
		elseif preset then
			ports.hint(button, data.title, own)
		end

		if allowed then
			connectClick(quick, button, container, own, data, run, hover)
		end

		if right then
			local function press(event)
				if input:pressConsumed(event) then
					return true
				end

				if
					Input.isButton(event, "Right")
					and not input:modified(event)
					and input:claimPress(event)
				then
					input:blockPress(event)
					right(button)
					return true
				end

				local plain = Input.isButton(event, "Left") and not input:modified(event)
				local reorder = not quick.model.readOnly and input:matches("moveItem", event, "drag", button)
				if data.index and (plain or reorder) and input:claimPress(event) then
					input:blockPress(event)
					beginMove(quick, button, container, event, data, plain, reorder, allowed, run)

					return true
				end

				return false
			end

			handlers[button] = press
			own:addCleanup(function()
				handlers[button] = nil
			end)

			own:track(button.InputBegan:Connect(press))
		end

		return button
	end
	quick.row = row
end

return Rows
