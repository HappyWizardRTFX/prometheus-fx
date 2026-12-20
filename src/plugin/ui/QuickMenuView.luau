--!strict
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.ThemeTokens)
local Colors = require(script.Parent.DesignTokens).colors
local Icons = require(script.Parent.Icons)
local GradientSwatch = require(script.Parent.GradientSwatch)
local IconImage = require(script.Parent.IconImage)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local Scale = require(script.Parent.PanelScale)
local PopupScale = require(script.Parent.PopupScale)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutController)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local TextService = game:GetService("TextService")

local Quick = {}
local rowHeight, headerHeight = 30, 32
type CachedRow = {
	button: TextButton,
	scope: Scope.Scope,
	appearance: string,
	index: number,
	width: number,
	data: any,
}
local reasons = {
	Number = "Numbers can't be added.",
	Slider = "Sliders can't be added.",
	Label = "Labels can't be added.",
	Image = "Pictures can't be added.",
	Drag = "Drag handles can't be added.",
	Text = "Text fields can't be added",
	Helper = "Settings helpers can't be added.",
	SessionImage = "Session images cannot be saved as favorites.",
	EmitterTrack = "This control applies to a specific emitter or track.",
}
local function textWidth(value, size)
	return TextService:GetTextSize(value, size, Enum.Font.GothamMedium, Vector2.new(4096, 30)).X
end

function Quick.new(parent: GuiObject, scope: Scope.Scope, input: Input.Input, model: any, ports: any)
	local registry = model.registry
	local shield = Gui.frame(parent, {
		Name = "QuickMenuShield",
		Size = UDim2.fromScale(1, 1),
		Active = true,
		BackgroundTransparency = 1,
		Visible = false,
		InputSink = Enum.InputSink.All,
		ZIndex = 130,
	})
	local layer = Gui.frame(
		shield,
		{ Name = "QuickMenuLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 131 }
	)
	scope:own(shield)
	input:addModal(shield, layer, scope)
	local handlers = {}
	local opened, applying = false, false
	local live = {}
	local anchor = Vector2.zero
	local rows: { any } = {}
	local selected = 0
	local titleWidths = {}
	local timings = { storage = 0, poll = 0, layout = 0, rows = 0 }
	local sourceEpoch, observed, revision
	local windowFirst, windowLast = -1, -1
	local contextScope, choiceScope = Scope.new(), Scope.new()
	local window: { [number]: CachedRow } = {}
	local windowCache = Gui.frame(layer, {
		Name = "CachedFavoriteRows",
		Visible = false,
		Interactable = false,
		BackgroundTransparency = 1,
	})
	local openEpoch = 0
	scope:addCleanup(function()
		for _, row in window do
			row.scope:destroy()
		end
		table.clear(window)
	end)
	local pendingChoice: thread?
	local numberEdit: { submit: (boolean?) -> (), box: TextBox }?
	local redraw: () -> ()
	local close: () -> ()
	local contextMenu: (Registry.Binding, Vector2, any?, GuiObject?) -> ()
	local choose: (any, Vector2?) -> ()

	local function panel(name: string, heading: string?, depth: number)
		local root = Gui.frame(layer, {
			Name = name,
			Visible = false,
			Active = true,
			InputSink = Enum.InputSink.All,
			ZIndex = depth,
			BackgroundTransparency = 0,
			BackgroundColor3 = Gui.tint("panel", Tokens.quickFavorites.surface),
			ClipsDescendants = true,
		})
		Gui.corner(root, 8)
		Gui.stroke(root, Gui.tint("border", Tokens.quickFavorites.border))
		local title = Gui.label(root, {
			Name = "Title",
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = heading or "",
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = Tokens.quickFavorites.title,
			Size = UDim2.new(1, -20, 0, 28),
			Position = UDim2.fromOffset(10, 0),
			ZIndex = depth + 1,
		})
		Gui.frame(root, {
			Name = "Divider",
			Position = UDim2.fromOffset(4, 28),
			Size = UDim2.new(1, -8, 0, 1),
			BackgroundColor3 = Gui.tint("border", Tokens.actionNotice.quietFill),
			Interactable = false,
			ZIndex = depth + 1,
		})
		local factor = PopupScale.attach(root, parent, scope, function()
			windowFirst = -1
			if opened and redraw then
				redraw()
			end
		end, Vector2.new(200, 72), true)
		table.insert(live, root)
		return {
			root = root,
			title = title,
			factor = factor,
			entries = {},
			buttons = {},
			active = 0,
			scroll = nil,
		} :: any
	end
	local main = panel("QuickMenu", "Quick Favorites", 133)
	local source = panel("QuickAddContext", nil, 141)
	local item = panel("QuickContext", nil, 141)
	local choices = panel("QuickChoices", nil, 147)
	local body = Gui.scroller(main.root, {
		Name = "Rows",
		Position = UDim2.fromOffset(4, headerHeight),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 134,
	})
	local empty = Gui.label(main.root, {
		Name = "Empty",
		Text = "",
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		Position = UDim2.fromOffset(10, 36),
		Size = UDim2.new(1, -20, 0, 50),
		TextSize = 13,
		ZIndex = 134,
		Font = Enum.Font.GothamMedium,
	})
	-- P498 item 10: an empty menu with the add gesture off offers a one-click Turn on.
	local turnOn = Gui.button(main.root, "Turn on", {
		Name = "TurnOnQuickAdd",
		Position = UDim2.new(0.5, 0, 0, 92),
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(96, 24),
		TextSize = 12,
		Visible = false,
		ZIndex = 135,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamMedium,
	})
	Gui.corner(turnOn, 5)

	local function place(view, point, width, height)
		local extent, factor = Scale.logicalSize(parent), view.factor.Scale
		width = math.max(1, math.min(math.clamp(width, 200, 340), (extent.X - 8) / factor))
		height = math.max(1, math.min(height, (extent.Y - 8) / factor))
		view.root.Size = UDim2.fromOffset(width, height)
		view.root.Position = UDim2.fromOffset(
			math.clamp(point.X, 4, math.max(4, extent.X - width * factor - 4)),
			math.clamp(point.Y, 4, math.max(4, extent.Y - height * factor - 4))
		)
		return width, height
	end
	local function fixedKey(command)
		local name = if command then command.shortcut else nil
		return if name and name ~= "OpenQuickMenu" and table.find(Names.actions, name) then name else nil
	end
	local function keyText(command)
		local key = fixedKey(command)
		local value = if key then ports.bindings()[key] else nil
		return if value and value ~= "" then Names.display(value) else ""
	end
	local function cancelChoiceTimer()
		if pendingChoice then
			task.cancel(pendingChoice)
			pendingChoice = nil
		end
	end
	local function clearChoices()
		numberEdit = nil
		choices.root.Visible = false
		choices.entries, choices.buttons, choices.active, choices.scroll = {}, {}, 0, nil
		choiceScope:destroy()
		choiceScope = Scope.new()
	end
	local function clearSubmenus()
		cancelChoiceTimer()
		source.root.Visible, item.root.Visible = false, false
		contextScope:destroy()
		contextScope = Scope.new()
		clearChoices()
	end
	close = function()
		if input.activeSurface == body then
			input:finish(true)
		end
		opened, shield.Visible, main.root.Visible = false, false, false
		openEpoch += 1
		clearSubmenus()
		for _, row in window do
			if row.button.Parent == body then
				row.button.Parent = windowCache
			end
		end
		windowFirst, windowLast = -1, -1
		rows, observed = {}, nil
	end
	scope:addCleanup(close)
	scope:track(input.widget.WindowFocusReleased:Connect(close))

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
			Size = UDim2.fromOffset(width, rowHeight),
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
		local key = if allowed then keyText(data.command) else data.reason or ""
		local endX = width - 10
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
		if key ~= "" then
			local maximum = math.floor(width * 0.37)
			local labelWidth = math.min(maximum, math.ceil(textWidth(key, if allowed then 13 else 12)) + 1)
			Gui.label(button, {
				Text = key,
				Font = Enum.Font.GothamMedium,
				TextSize = if allowed then 13 else 12,
				TextXAlignment = Enum.TextXAlignment.Right,
				Position = UDim2.fromOffset(endX - labelWidth, 0),
				Size = UDim2.fromOffset(labelWidth, rowHeight),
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
			Size = UDim2.fromOffset(math.max(0, endX - left), rowHeight),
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
			local pressedEpoch = setmetatable({}, { __mode = "k" })
			own:track(button.InputBegan:Connect(function(event)
				if opened and button.Parent == container and Input.isButton(event, "Left") then
					pressedEpoch[event] = openEpoch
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
				cancelChoiceTimer()
			end))
			own:track(button.Activated:Connect(function(event)
				if
					opened
					and button.Parent == container
					and (
						not event
						or (
							Input.isButton(event, "Left")
							and not input:pressConsumed(event)
							and pressedEpoch[event] == openEpoch
						)
					)
				then
					run()
				end
			end))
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
				local reorder = not model.readOnly and input:matches("moveItem", event, "drag", button)
				if data.index and (plain or reorder) and input:claimPress(event) then
					input:blockPress(event)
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
						if not reorder or model.readOnly or #rows == 0 then
							return
						end
						local target = math.clamp(
							1 + math.floor((point.Y + Scale.canvasPosition(body).Y) / rowHeight),
							1,
							#rows
						)
						local targetRow = rows[target]
						destination = if targetRow then targetRow.index else sourceIndex
						marker.Position, marker.Visible =
							UDim2.fromOffset(4, (target - 1) * rowHeight), destination ~= sourceIndex
					end, function(cancelled)
						marker:Destroy()
						if not cancelled and opened and before == model.raw then
							if moved and reorder and not model.readOnly then
								model:move(sourceIndex, destination)
								redraw()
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

	local function menu(view, point, title, entries, own)
		local width = textWidth(title, 13) + 20
		for _, entry in entries do
			width = math.max(width, textWidth(entry.title, 15) + (if entry.icon then 48 else 22))
		end
		local w, h = place(view, point, width, headerHeight + #entries * rowHeight + 4)
		view.title.Text = title
		view.root.Visible = true
		local container = Gui.scroller(view.root, {
			Position = UDim2.fromOffset(4, headerHeight),
			Size = UDim2.fromOffset(w - 8, h - headerHeight - 4),
			CanvasSize = UDim2.fromOffset(0, #entries * rowHeight),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = view.root.ZIndex + 2,
		})
		own:own(container)
		view.entries, view.buttons, view.active = entries, {}, 0
		view.scroll = container
		for index, entry in entries do
			view.buttons[index] =
				row(container, own, w - 8, (index - 1) * rowHeight, entry, entry.run or function() end)
		end
	end

	local function execute(data)
		local allowed, reason = registry:poll(data.id, data.value)
		if not allowed then
			ports.notice(reason or "This action is unavailable right now.", false, anchor)
			return
		end
		local point = anchor + Vector2.new(12, 12)
		applying = true
		close()
		local ok, problem, outcome = registry:run(data.id, data.value)
		applying = false
		if outcome then
			ports.notice(
				outcome.message or "",
				outcome.status == "Applied",
				point,
				if outcome.undo then 4 else nil
			)
		elseif not ok and problem then
			ports.notice(problem, false, point)
		end
	end
	local function editNumber(editor: Registry.NumberEdit, point: Vector2, title: string, layout: string?)
		clearChoices()
		place(choices, point, math.max(224, textWidth(title, 13) + 22), 110)
		choices.title.Text = title
		choices.root.Visible = true
		local depth = choices.root.ZIndex + 2
		local content = Gui.frame(choices.root, {
			Name = "NumberEditor",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = depth,
		})
		choiceScope:own(content)
		Gui.label(content, {
			Text = editor.detail,
			TextSize = 11,
			Position = UDim2.fromOffset(10, 32),
			Size = UDim2.new(1, -20, 0, 18),
			ZIndex = depth,
		})
		local box = Gui.textbox(content, {
			Name = "NumberValue",
			Text = string.format("%.9g", editor.value),
			Position = UDim2.fromOffset(10, 52),
			Size = UDim2.new(1, -82, 0, 24),
			ZIndex = depth,
		})
		local apply = Gui.button(content, "Apply", {
			Position = UDim2.new(1, -66, 0, 52),
			Size = UDim2.fromOffset(56, 24),
			TextSize = 11,
			ZIndex = depth,
		})
		local notice = Gui.label(content, {
			Name = "Problem",
			Text = "",
			TextSize = 10,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Position = UDim2.fromOffset(10, 80),
			Size = UDim2.new(1, -20, 0, 28),
			Visible = false,
			ZIndex = depth,
		})
		local form: { submit: (boolean?) -> (), box: TextBox }
		local submittedText: string? = nil
		local function applyValue()
			if numberEdit ~= form or applying then
				return
			end
			local value, errorText = Arithmetic.evaluate(box.Text, editor.value)
			if not value or value ~= value or math.abs(value) == math.huge then
				notice.Text, notice.Visible = errorText or "Enter a number.", true
				return
			end
			applying = true
			local called, ok, problem = pcall(editor.apply, value, layout)
			applying = false
			if numberEdit ~= form then
				return
			end
			if called and ok then
				clearChoices()
				observed = nil
				redraw()
			else
				notice.Text, notice.Visible = problem or "The value could not be changed.", true
			end
		end
		form = {
			box = box,
			submit = function(explicit)
				local text = box.Text
				-- A queued FocusLost can repeat the keyboard submit. A later
				-- explicit Enter must still be able to retry a refused value.
				if explicit or submittedText ~= text then
					submittedText = text
					applyValue()
				end
			end,
		}
		numberEdit = form
		choiceScope:track(apply.Activated:Connect(function()
			form.submit(true)
		end))
		choiceScope:track(box.FocusLost:Connect(function(enter)
			if enter then
				task.defer(form.submit)
			end
		end))
		Numeric.selectAll(box, function()
			return numberEdit == form
		end)
	end
	choose = function(data, point)
		cancelChoiceTimer()
		if not data or not data.allowed then
			return
		end
		local command = data.command
		local origin = point or anchor + Vector2.new(34, rowHeight)
		if command and command.numberEdit then
			local editor = command.numberEdit()
			if not editor then
				ports.notice(
					data.reason or "This value cannot be edited for the current selection.",
					false,
					anchor
				)
			elseif not editor.layouts then
				editNumber(editor, origin, data.title)
			else
				clearChoices()
				local entries = {}
				for _, option in editor.layouts do
					table.insert(entries, {
						title = option.title,
						icon = option.icon,
						run = function()
							editNumber(editor, origin, data.title .. " · " .. option.title, option.value)
						end,
					})
				end
				menu(choices, origin, "Choose a layout", entries, choiceScope)
			end
			return
		end
		if not data.submenu then
			execute(data)
			return
		end
		clearChoices()
		local entries = {}
		local current = command.value and command.value(registry.context())
		for _, option in command.options do
			local allowed, reason = registry:poll(command.id, option.value)
			local optionData = {
				id = command.id,
				value = option.value,
				command = command,
				title = option.title,
				icon = option.icon or command.icon,
				allowed = allowed,
				reason = reason,
				current = current == option.value,
			}
			optionData.run = function()
				execute(optionData)
			end
			table.insert(entries, optionData)
		end
		menu(choices, origin, command.title, entries, choiceScope)
	end
	contextMenu = function(binding, point, record, picked)
		clearSubmenus()
		if not record then
			main.root.Visible = false
		end
		local command = registry:lookup(binding.id)
		local title = if record then record.title else binding.title
		local entries: { any } = {}
		local function change(value, index)
			local existing = index or model:contains(binding.id, value)
			local label = if command then registry:title(binding.id, value) or title else title
			local name = if existing then "Remove from Quick Favorites" else "Add to Quick Favorites"
			if not record and command and command.kind == "choice" then
				if value ~= nil then
					local optionTitle = label
					for _, option in command.options or {} do
						if option.value == value then
							optionTitle = option.title
							break
						end
					end
					name = (if existing then "Remove “" else "Add “")
						.. optionTitle
						.. "” "
						.. (if existing then "from" else "to")
						.. " Quick Favorites"
				elseif binding.value ~= nil then
					name = (if existing then "Remove all " else "Add all ") .. command.title .. " options"
				end
			end
			table.insert(entries, {
				title = name,
				plain = true,
				allowed = not model.readOnly,
				icon = if record or (value == nil and binding.value ~= nil)
					then nil
					else if existing then "FavoriteStarFilled" else "FavoriteStar",
				run = function()
					local applied = if existing then model:remove(existing) else model:add(binding.id, value)
					if applied then
						ports.notice(
							(
								if existing
									then "Removed from Quick Favorites: "
									else "Added to Quick Favorites: "
							) .. label,
							true,
							point
						)
					elseif model.message then
						ports.notice(model.message, false, point)
					end
					if record then
						clearSubmenus()
						redraw()
					else
						close()
					end
				end,
			})
		end
		if not record and not binding.eligible then
			table.insert(entries, {
				title = binding.reason or reasons[binding.role] or "This button can't be added yet.",
				plain = true,
				allowed = false,
			})
		else
			change(binding.value, if record then record.index else nil)
			if not record and command and command.kind == "choice" and binding.value ~= nil then
				change(nil)
			end
		end
		local key = fixedKey(command)
		if key then
			local chord = keyText(command)
			table.insert(entries, {
				title = if chord ~= "" then "Change key · " .. chord .. "…" else "Assign key…",
				plain = true,
				run = function()
					close()
					ports.shortcut(command, binding.value)
				end,
			})
		end
		if not record and ports.contextOptions then
			for _, option in ports.contextOptions(binding, picked) do
				local invoke = option.run
				option.run = function()
					close()
					invoke()
				end
				table.insert(entries, option)
			end
		end
		menu(if record then item else source, point, title, entries, contextScope)
	end

	redraw = function()
		if not opened or not main.root.Visible or scope.destroyed then
			return
		end
		local started = os.clock()
		local epoch = if ports.epoch then ports.epoch() else nil
		local fresh = observed ~= model.raw or revision ~= registry.revision or epoch ~= sourceEpoch
		if fresh then
			rows, observed, revision, sourceEpoch = model:rows(""), model.raw, registry.revision, epoch
			windowFirst = -1
		end
		local prepared = os.clock()
		timings.poll = (prepared - started) * 1000
		local scopeLabel = if ports.scopeLabel then ports.scopeLabel() else nil
		main.title.Text = if scopeLabel then "Quick Favorites · " .. scopeLabel else "Quick Favorites"
		local maxWidth = math.max(200, textWidth(main.title.Text, 13) + 20)
		if fresh then
			local currentWidths = {}
			for _, data in rows do
				if not data.target or data.target.kind ~= "EffectPreset" then
					local title = data.title
					local width = currentWidths[title] or titleWidths[title] or textWidth(title, 15)
					currentWidths[title] = width
					maxWidth = math.max(maxWidth, width + 102)
				end
			end
			titleWidths = currentWidths
			main.root:SetAttribute("PFXFavoritesWidth", math.min(maxWidth, 340))
		end
		local isEmpty = #rows == 0
		local offerTurnOn = isEmpty
			and ports.turnOnQuickAdd ~= nil
			and Gestures.value("quickAdd", input.mouseSettings) == "Off"
		local height = if isEmpty
			then (if offerTurnOn then 124 else 94)
			else headerHeight + 4 + math.min(#rows, 16) * rowHeight
		local w, h = place(
			main,
			anchor - Vector2.new(0, (headerHeight + rowHeight / 2) * main.factor.Scale),
			math.max(maxWidth, main.root:GetAttribute("PFXFavoritesWidth") or 200),
			height
		)
		body.Visible, empty.Visible = not isEmpty, isEmpty
		turnOn.Visible = offerTurnOn
		if isEmpty then
			local bind = Gestures.value("quickAdd", input.mouseSettings)
			empty.Text = if bind == "Off"
				then "Nothing here yet\nTurn on “Add to Quick Favorites” in Settings › Mouse"
				else "Nothing here yet\n"
					.. bind:gsub("%+", " + "):gsub("Right click", "right-click")
					.. " any button to add it"
			return
		end
		local viewport = math.max(1, h - headerHeight - 4)
		body.Size, body.CanvasSize = UDim2.fromOffset(w - 8, viewport), UDim2.fromOffset(0, #rows * rowHeight)
		local offset = Scale.canvasPosition(body).Y
		local first = math.max(1, math.floor(offset / rowHeight))
		local last = math.min(#rows, math.ceil((offset + viewport) / rowHeight) + 1)
		if first == windowFirst and last == windowLast then
			return
		end
		local mounting = os.clock()
		timings.layout = (mounting - prepared) * 1000
		windowFirst, windowLast = first, last
		for slot, cached in window do
			if cached.index < first or cached.index > last or cached.width ~= w then
				cached.button.Parent = windowCache
				if cached.width ~= w then
					cached.scope:destroy()
					window[slot] = nil
				end
			end
		end
		for index = first, last do
			local data = rows[index]
			data.selected = index == selected
			local slot = 1 + (index - 1) % 18
			local cached = window[slot]
			local key = keyText(data.command)
			local checked = data.command
					and data.command.kind == "toggle"
					and data.command.value
					and data.command.value(registry.context()) == true
				or false
			local appearance = table.concat({
				data.id,
				tostring(data.value),
				data.title,
				data.icon or "",
				data.thumbnail or "",
				tostring(data.thumbnailTint),
				tostring(data.gradientThumbnail),
				data.reason or "",
				tostring(data.current),
				tostring(data.allowed),
				tostring(data.submenu),
				tostring(checked),
				key,
			}, "\0")
			if cached and cached.appearance == appearance then
				for name, value in data do
					cached.data[name] = value
				end
				cached.index = index
				cached.button.Position = UDim2.fromOffset(0, (index - 1) * rowHeight)
				cached.button.BackgroundTransparency = if data.selected then 0 else 1
				cached.button.Parent = body
			else
				if cached then
					cached.scope:destroy()
				end
				local own = Scope.new()
				local current = table.clone(data)
				local button: TextButton
				button = row(body, own, w - 12, (index - 1) * rowHeight, current, function()
					choose(current)
				end, function(target)
					contextMenu(
						{ id = current.id, value = current.value, title = current.title, eligible = true },
						Scale.logicalPosition(target, parent) + Vector2.new(0, rowHeight),
						current
					)
				end, function()
					if current.submenu then
						cancelChoiceTimer()
						pendingChoice = task.delay(0.15, function()
							pendingChoice = nil
							if
								opened
								and button.Parent == body
								and not source.root.Visible
								and not item.root.Visible
							then
								choose(
									current,
									Scale.logicalPosition(button, parent) + Vector2.new(w - 10, 0)
								)
							end
						end)
					end
				end)
				window[slot] = {
					button = button,
					scope = own,
					appearance = appearance,
					index = index,
					width = w,
					data = current,
				}
			end
		end
		timings.rows = (os.clock() - mounting) * 1000
	end
	scope:track(body:GetPropertyChangedSignal("CanvasPosition"):Connect(redraw))
	scope:track(turnOn.Activated:Connect(function()
		local run = ports.turnOnQuickAdd
		if turnOn.Visible and run and run() then
			redraw()
		end
	end))
	local function open()
		if ports.modal() or ports.typing() or input.active or not ports.before() then
			return false
		end
		local started = os.clock()
		model:refresh()
		ports.snapshot()
		timings.storage = (os.clock() - started) * 1000
		clearSubmenus()
		openEpoch += 1
		opened, shield.Visible, main.root.Visible = true, true, true
		anchor, selected, observed, windowFirst = input:position(parent), 0, nil, -1
		Scale.setCanvasPosition(body, Vector2.zero)
		redraw()
		return true
	end
	local function key(name, shift, control, alt)
		if
			Shortcuts.chord(name, shift, control, alt) == ports.bindings().OpenQuickMenu
			and not ports.typing()
		then
			if opened then
				close()
				return true
			end
			return open()
		end
		if not opened then
			return false
		end
		if numberEdit then
			if name == "Escape" then
				clearChoices()
			elseif name == "Return" or name == "KeypadEnter" then
				numberEdit.submit(true)
			end
			return true
		end
		if name == "Escape" then
			close()
			return true
		end
		local current = if source.root.Visible
			then source
			elseif item.root.Visible then item
			elseif choices.root.Visible then choices
			else nil
		if current then
			if name == "Left" and current == choices then
				clearSubmenus()
				return true
			end
			if name == "Up" or name == "Down" then
				local step = if name == "Up" then -1 else 1
				local index = if current.active == 0 and step == -1
					then #current.entries
					else current.active + step
				while current.entries[index] and current.entries[index].allowed == false do
					index += step
				end
				if current.entries[index] then
					if current.buttons[current.active] then
						current.buttons[current.active].BackgroundTransparency = 1
					end
					current.buttons[index].BackgroundTransparency = 0
					current.active = index
					local top = (index - 1) * rowHeight
					local scroller = current.scroll
					local offset, height = Scale.canvasPosition(scroller).Y, Scale.logicalSize(scroller).Y
					if top < offset or top + rowHeight > offset + height then
						Scale.setCanvasPosition(
							scroller,
							Vector2.new(0, if top < offset then top else top + rowHeight - height)
						)
					end
				end
			elseif name == "Return" or name == "KeypadEnter" then
				local entry = current.entries[if current.active == 0 then 1 else current.active]
				if entry and entry.allowed ~= false and entry.run then
					entry.run()
				end
			end
			return true
		end
		if name == "Up" or name == "Down" then
			local delta = if name == "Up" then -1 else 1
			local index = if selected == 0 and delta == -1 then #rows else selected + delta
			while rows[index] and not rows[index].allowed do
				index += delta
			end
			if rows[index] then
				selected = index
				local y = rowHeight * (index - 1)
				local offset, height = Scale.canvasPosition(body).Y, Scale.logicalSize(body).Y
				if y < offset or y + rowHeight > offset + height then
					Scale.setCanvasPosition(
						body,
						Vector2.new(0, if y < offset then y else y + rowHeight - height)
					)
				end
				windowFirst = -1
				redraw()
			end
		elseif name == "Return" or name == "KeypadEnter" or name == "Right" then
			local index = selected
			if index == 0 then
				for i, candidate in rows do
					if candidate.allowed then
						index = i
						break
					end
				end
			end
			local data = rows[index]
			if data and (name ~= "Right" or data.submenu or (data.command and data.command.numberEdit)) then
				choose(data)
			end
		end
		return true
	end
	local function press(event, hit)
		if not Input.isPress(event.UserInputType) then
			return false
		end
		if input:pressConsumed(event) then
			return true
		end
		local object = hit or ports.pick()
		if opened then
			if
				Input.isPress(event.UserInputType)
				and input:matches("quickAdd", event, "click")
				and source.root.Visible
			then
				if input:claimPress(event) then
					input:blockPress(event)
					close()
				end
				return true
			end
			local node = object
			while node and node ~= layer do
				if handlers[node] then
					return handlers[node](event)
				end
				node = node.Parent
			end
			for _, view in live do
				if view.Visible and input:inside(view) then
					return false
				end
			end
			if input:claimPress(event) then
				input:blockPress(event)
				close()
			end
			return true
		end
		if input.active or ports.typing() or not input:matches("quickAdd", event, "click") then
			return false
		end
		if not object or input:modalBlocked(object) then
			return false
		end
		local binding = registry:binding(object)
		if not binding or (ports.modal() and not ports.contextAllowed(object, binding)) then
			return false
		end
		ports.snapshot()
		binding = registry:binding(object)
		if
			not binding
			or input:modalBlocked(object)
			or (ports.modal() and not ports.contextAllowed(object, binding))
		then
			return false
		end
		if not input:claimPress(event) then
			return true
		end
		input:blockPress(event)
		model:refresh()
		openEpoch += 1
		opened, shield.Visible, main.root.Visible = true, true, false
		anchor = input:position(parent)
		contextMenu(binding, anchor + Vector2.new(2, 2), nil, object)
		return true
	end
	scope:track(shield.InputBegan:Connect(function(event)
		if opened then
			press(event, nil)
		end
	end))
	return {
		open = open,
		close = close,
		key = key,
		press = press,
		render = redraw,
		model = model,
		timings = function()
			return table.clone(timings)
		end,
		isOpen = function()
			return opened
		end,
		actionPoint = function()
			return if applying then anchor + Vector2.new(12, 12) else nil
		end,
		applyingChoice = function()
			return applying
		end,
		typing = function()
			return numberEdit ~= nil and numberEdit.box:IsFocused()
		end,
		root = main.root,
		body = body,
		empty = empty,
		context = source.root,
		itemContext = item.root,
		choices = choices.root,
		showContext = contextMenu,
	}
end
return Quick
