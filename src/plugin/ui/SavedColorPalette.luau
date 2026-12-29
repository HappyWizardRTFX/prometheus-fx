--!strict
local PanelScale = require(script.Parent.PanelScale)
local ColorMath = require(script.Parent.Parent.editor.ColorMath)
local Confirm = require(script.Parent.ConfirmDialog)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Action = require(script.Parent.ActionLease)
local Tooltip = require(script.Parent.Tooltip)

local Palette = {}

export type Port = { read: () -> { string }, write: (({ string }) -> boolean) -> (boolean, string?) }

function Palette.normalize(raw: { string }): { string }
	local slots = { "", "", "", "", "" }

	for i = 1, 5 do
		local value = raw[i]
		if type(value) == "string" then
			local hex = string.gsub(value, "^#", "")
			if string.match(hex, "^%x%x%x%x%x%x$") then
				slots[i] = "#" .. string.upper(hex)
			end
		end
	end

	return slots
end

function Palette.new(
	frame: Frame,
	newSwatch: TextButton,
	input: Input.Input,
	scope: Scope.Scope,
	port: Port,
	current: () -> Color3,
	settle: () -> boolean,
	apply: (Color3) -> (),
	context: () -> Draft.Context?,
	status: TextLabel
)
	local dialog = Confirm.get(input)
	local root = Gui.frame(
		frame,
		{ Name = "SavedColors", Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1, ZIndex = 81 }
	)
	root:SetAttribute("PFXWheelOwner", "ColorPalette")

	Gui.label(root, {
		Text = "Saved colors",
		Position = UDim2.fromOffset(12, 5),
		Size = UDim2.fromOffset(200, 16),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
		ZIndex = 82,
	})

	local buttons: { TextButton } = {}
	local strokes: { UIStroke } = {}

	for i = 1, 5 do
		local button = Gui.button(root, "+", {
			Name = "Slot" .. i,
			Position = UDim2.fromOffset(12 + (i - 1) * 38, 24),
			Size = UDim2.fromOffset(32, 28),
			TextSize = 14,
			ZIndex = 82,
		})
		button:SetAttribute("PFXUserColor", true)

		buttons[i] = button
		strokes[i] = Gui.stroke(button, Gui.tint("border", Gui.colors.border))

		Tooltip.attach(
			button,
			"Saved color slot "
				.. tostring(i)
				.. " — Click to save or apply a color · Drag to Trash to clear.",
			scope
		)
	end

	local trash = Gui.button(root, "", {
		Name = "ClearSavedColor",
		Position = UDim2.fromOffset(236, 24),
		Size = UDim2.fromOffset(28, 28),
		ZIndex = 82,
	})
	Icons.mount(trash, "Trash", Gui.colors.muted)

	Tooltip.attach(
		trash,
		"Clear saved color — Click to clear the selected slot, or drag a color here · Right-click to clear all.",
		scope
	)

	local ghost = Gui.frame(frame, {
		Name = "SavedColorDrag",
		Size = UDim2.fromOffset(24, 24),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
		Interactable = false,
		ZIndex = 89,
	})
	ghost:SetAttribute("PFXUserColor", true)

	Gui.corner(ghost, 5)
	Gui.stroke(ghost, Gui.colors.text)

	local shield = Gui.button(frame, "", {
		Name = "SavedColorMenuShield",
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 86,
	})

	local menu = Gui.frame(frame, {
		Name = "SavedColorMenu",
		Visible = false,
		Size = UDim2.fromOffset(178, 96),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Active = true,
		ZIndex = 87,
	})
	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))

	input:addModal(shield, menu)
	local selected: number? = nil
	local generation = 0
	local drag: {
		source: number?,
		hex: string,
		start: Vector2,
		moved: boolean,
		owner: Draft.Context?,
		generation: number,
	}? =
		nil

	local render: () -> ()

	local function closeMenu()
		menu.Visible, shield.Visible = false, false
	end

	local function write(edit: ({ string }) -> boolean): boolean
		local ok, message = port.write(edit)

		if frame.Parent and not scope.destroyed then
			status.Text = if ok
				then "Saved colors updated."
				else message or "Saved colors could not be confirmed."

			render()
		end

		return ok
	end

	local function valid(owner: Draft.Context?): boolean
		local live = context()

		return frame.Visible
			and live ~= nil
			and owner ~= nil
			and live.owner == owner.owner
			and live.epoch == owner.epoch
			and live.revision == owner.revision
			and live.keyId == owner.keyId
			and not (owner.owner and owner.owner.closed)
	end

	local function saveSlot(index: number, color: Color3): boolean
		if not settle() then
			return false
		end

		local hex = "#" .. string.upper(color:ToHex())
		selected = index

		return write(function(slots)
			slots[index] = hex
			return true
		end)
	end

	local function applySlot(index: number): boolean
		if not settle() or not frame.Visible then
			return false
		end

		local slots = Palette.normalize(port.read())
		selected = index

		if slots[index] == "" then
			return saveSlot(index, current())
		end

		apply(ColorMath.fromSavedHex(slots[index]))
		render()
		return true
	end

	local function clear(index: number?): boolean
		local slot = index or selected
		if not slot then
			return false
		end

		return write(function(slots)
			slots[slot] = ""
			return true
		end)
	end

	local function clearAll(expected: { string }?): boolean
		return write(function(slots)
			if expected then
				for i = 1, 5 do
					if slots[i] ~= expected[i] then
						return false
					end
				end
			end

			for i = 1, 5 do
				slots[i] = ""
			end

			return true
		end)
	end

	local function contains(object: GuiObject, point: Vector2): boolean
		local top = PanelScale.logicalPosition(object, frame)

		return point.X >= top.X
			and point.Y >= top.Y
			and point.X <= top.X + PanelScale.logicalSize(object).X
			and point.Y <= top.Y + PanelScale.logicalSize(object).Y
	end

	local function finish(cancel: boolean)
		local active = drag
		drag = nil
		ghost.Visible = false

		if not active or cancel or active.generation ~= generation or not valid(active.owner) then
			return
		end

		local point = input:position(frame)
		if (point - active.start).Magnitude >= 4 then
			active.moved = true
		end

		if not active.moved then
			if active.source then
				applySlot(active.source)
			end

			return
		end

		if active.source and active.hex == "" then
			return
		end

		if active.source and contains(trash, point) then
			write(function(slots)
				if slots[active.source :: number] ~= active.hex then
					return false
				end

				slots[active.source :: number] = ""
				return true
			end)

			return
		end

		for index, button in buttons do
			if contains(button, point) then
				selected = index

				if active.source == index then
					return
				end

				write(function(slots)
					if active.source then
						if slots[active.source] ~= active.hex then
							return false
						end

						slots[active.source], slots[index] = slots[index], active.hex
					else
						slots[index] = active.hex
					end

					return true
				end)

				return
			end
		end
	end

	local function press(source: number?, event: InputObject)
		if
			event.UserInputType ~= Enum.UserInputType.MouseButton1
			or not frame.Visible
			or input:isBlocked(event, if source then buttons[source] else newSwatch)
			or not input:claimPress(event)
		then
			return
		end

		input:finish(false)

		if not settle() then
			return
		end

		local slots = Palette.normalize(port.read())
		local hex = if source then slots[source] else "#" .. string.upper(current():ToHex())

		-- Empty slots remain click targets; they never drag an invented color.
		local start = input:position(frame)

		input:begin(event, frame, function(point, delta)
			local active = drag
			if not active then
				return
			end

			active.moved = active.moved or delta.Magnitude >= 4
			ghost.Visible = active.moved and active.hex ~= ""
			ghost.Position = UDim2.fromOffset(point.X, point.Y)

			if active.hex ~= "" then
				Gui.paint(ghost, "BackgroundColor3", ColorMath.fromSavedHex(active.hex))
			end
		end, finish, true)

		drag = {
			source = source,
			hex = hex,
			start = start,
			moved = false,
			owner = context(),
			generation = generation,
		}
	end

	local function cancel()
		dialog.dismiss(root)
		generation += 1

		if drag then
			input:finish(true)
		end

		drag = nil
		ghost.Visible = false
		closeMenu()
	end

	local menuActions: { [string]: TextButton } = {}
	local actions: { [TextButton]: any } = {}

	local function menuAction(name: string): boolean
		closeMenu()

		if name == "Apply" and selected then
			return applySlot(selected)
		elseif name == "Clear" then
			return clear(nil)
		elseif name == "ClearAll" then
			local owner, before = context(), Palette.normalize(port.read())

			return dialog.show(
				root,
				"Clear all saved colors?",
				"Remove the colors from all five saved slots.",
				"Clear colors",
				function(accepted)
					if not accepted then
						return true
					end

					if not valid(owner) then
						return false
					end

					return clearAll(before)
				end,
				trash
			)
		end

		return false
	end

	for i, item in { { "Apply", "Apply" }, { "Clear", "Clear" }, { "ClearAll", "Clear all saved colors" } } do
		local button = Gui.button(menu, item[2], {
			Name = item[1],
			Position = UDim2.fromOffset(4, 4 + (i - 1) * 30),
			Size = UDim2.fromOffset(170, 28),
			TextSize = 10,
			ZIndex = 88,
		})
		menuActions[item[1]] = button

		actions[button] = Action.bind(button, scope, input, context, function()
			return generation
		end, function()
			return frame.Visible
		end, function()
			return menuAction(item[1])
		end)
	end

	local function openMenu(index: number?)
		if not frame.Visible or not context() then
			return
		end

		selected = index or selected
		menuActions.Apply.Active = selected ~= nil
		menuActions.Clear.Active = selected ~= nil

		local anchor = if index then buttons[index] else trash
		local point = PanelScale.logicalPosition(anchor, frame)
		menu.Position = UDim2.fromOffset(
			math.clamp(point.X, 4, math.max(4, PanelScale.logicalSize(frame).X - 182)),
			math.clamp(point.Y + 30, 4, math.max(4, PanelScale.logicalSize(frame).Y - 100))
		)
		menu.Visible, shield.Visible = true, true
	end

	scope:track(shield.InputBegan:Connect(function(event)
		if Input.isPress(event.UserInputType) and input:claimPress(event) then
			input:blockPress(event)
			closeMenu()
		end
	end))

	for i, button in buttons do
		scope:track(button.InputBegan:Connect(function(event)
			press(i, event)
		end))

		actions[button] = Action.bind(button, scope, input, context, function()
			return generation
		end, function(right)
			return right and frame.Visible
		end, function()
			return false
		end, function()
			openMenu(i)
			return true
		end)
	end

	scope:track(newSwatch.InputBegan:Connect(function(event)
		press(nil, event)
	end))

	actions[trash] = Action.bind(trash, scope, input, context, function()
		return generation
	end, function()
		return frame.Visible
	end, function()
		return clear(nil)
	end, function()
		openMenu(nil)
		return true
	end, nil, "clearColors")

	render = function()
		local slots = Palette.normalize(port.read())

		for i, button in buttons do
			button.Text = if slots[i] == "" then "+" else ""
			Gui.paint(
				button,
				"BackgroundColor3",
				if slots[i] == ""
					then Gui.tint("canvas", Gui.colors.canvas)
					else ColorMath.fromSavedHex(slots[i])
			)

			Gui.paint(
				strokes[i],
				"Color",
				if selected == i
					then Gui.tint("accent", Gui.colors.accent)
					else Gui.tint("border", Gui.colors.border)
			)
		end
	end

	render()

	return {
		root = root,
		slots = buttons,
		trash = trash,
		newSwatch = newSwatch,
		menu = menu,
		menuActions = menuActions,
		actions = actions,
		press = press,
		finish = finish,
		cancel = cancel,
		render = render,
		applySlot = applySlot,
		saveSlot = saveSlot,
		clear = clear,
		clearAll = clearAll,
		confirmation = dialog,
		openMenu = openMenu,
		menuAction = menuAction,

		active = function()
			return drag ~= nil
		end,

		selected = function()
			return selected
		end,
	}
end

return Palette
