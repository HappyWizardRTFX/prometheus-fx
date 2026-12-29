--!strict
-- One row for every setting that matches.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Rows = {}

local function smallButton(parent: Instance, text: string, name: string): TextButton
	return Gui.button(parent, text, {
		Name = name,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0, 20),
		Size = UDim2.fromOffset(math.max(52, Helpers.textWidth(text, 10, Enum.Font.GothamMedium) + 20), 22),
		TextSize = 10,
		ZIndex = 95,
	})
end

-- Tells whether the mouse is on a button inside the row.
local function onChildControl(search: Context.Context, row: Context.Row): boolean
	local port = search.port

	if not port.input then
		return false
	end

	for _, control: GuiObject? in { row.example, row.remove, row.button, row.fix } do
		if control and control.Visible and port.input:inside(control) then
			return true
		end
	end

	return false
end

-- One button for every value.
local function addChoices(
	search: Context.Context,
	row: Context.Row,
	entry: Context.Entry,
	options: { Context.Option }
)
	local root, left = row.root, row.left

	local holder = Gui.frame(root, {
		Name = "Choices",
		Position = UDim2.fromOffset(left, 42),
		Size = UDim2.new(1, -(left + 10), 0, 24),
		BackgroundTransparency = 1,
		ZIndex = 94,
	})
	row.choiceBox = holder

	local total = #options

	for index, option in options do
		local button = Gui.button(holder, option.label, {
			Name = option.value,
			Position = UDim2.new((index - 1) / total, 2, 0, 0),
			Size = UDim2.new(1 / total, -4, 1, 0),
			TextSize = 11,
			ZIndex = 95,
		})
		Gui.corner(button, 5)

		local stroke = Gui.stroke(button, Gui.tint("selStroke", Tokens.colors.selStroke), 1.5)
		stroke.Enabled = false
		row.choices[option.value], row.strokes[option.value] = button, stroke

		search.scope:track(button.Activated:Connect(function()
			if search.active and entry.set then
				entry.set(option.value)
			end
		end))
	end
end

-- The cross that clears a keyboard shortcut.
local function addRemove(search: Context.Context, row: Context.Row, keyName: string)
	local root = row.root

	local port = search.port
	local scope = search.scope

	local remove = Gui.button(root, "", {
		Name = "Remove",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0, 20),
		Size = UDim2.fromOffset(22, 24),
		ZIndex = 95,
	})
	Gui.corner(remove, 5)

	local removeIcon = Icons.mount(remove, "Close", Gui.colors.text, 12)
	removeIcon.Position = UDim2.fromScale(0.5, 0.5)
	remove:SetAttribute("PFXCompactHint", true)

	Tooltip.attach(remove, "Remove shortcut " .. Helpers.EMDASH .. " Clear this keyboard shortcut.", scope)

	row.remove = remove
	row.removeIcon = removeIcon

	scope:track(remove.Activated:Connect(function()
		if search.active and remove.Active and port.removeBinding then
			port.removeBinding(keyName)
		end
	end))
end

-- The button that shows how the setting works.
local function addExample(search: Context.Context, row: Context.Row, exampleId: string)
	local root = row.root

	local scope = search.scope

	local example = Gui.button(root, "", {
		Name = "Example",
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(28, 28),
		BackgroundTransparency = 1,
		ZIndex = 99,
	})
	local picture = Icons.mount(example, "Example", Gui.colors.muted, 20)
	Icons.scale(picture, 18 / 20)

	picture.AnchorPoint, picture.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
	example:SetAttribute("HintOnly", true)
	Tooltip.attach(example, "Example " .. Helpers.EMDASH .. " See how this setting works.", scope)
	row.example = example

	scope:track(example.Activated:Connect(function()
		if search.active then
			search.port.examples.open(exampleId, example)
		end
	end))
end

-- Creates makeRow.
function Rows.create(search: Context.Context)
	local scope = search.scope

	local rows: { [string]: Context.Row } = {}
	search.rows = rows

	local function makeRow(entry: Context.Entry): Context.Row
		local root = Gui.frame(search.results, {
			Name = "Result" .. entry.id,
			Size = UDim2.new(1, -6, 0, 40),
			BackgroundColor3 = Gui.tint("cardBg", Tokens.colors.cardBg),
			Visible = false,
			ZIndex = 92,
		})
		Gui.corner(root, 6)

		local hit = Gui.button(root, "", {
			Name = "Hit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = 93,
		})

		local left = 10
		local icon: Frame? = nil
		if entry.icon then
			local glyph = Icons.mount(root, entry.icon, Gui.colors.muted, 16)
			glyph.Position = UDim2.fromOffset(18, 20)
			icon = glyph
			left = 34
		end

		local titlePos = UDim2.fromOffset(left, 4)
		local titleSize = UDim2.new(1, -(left + 10), 0, 18)
		local marks = Helpers.makeMarkPool(root, titlePos, titleSize, 93)

		local title = Gui.label(root, {
			Name = "Title",
			Text = entry.title,
			Position = titlePos,
			Size = titleSize,
			Font = Enum.Font.GothamMedium,
			ZIndex = 94,
		})
		Cards.masterTextSize(title, 13)

		local hint = Gui.label(root, {
			Name = "Hint",
			Position = UDim2.fromOffset(left, 22),
			Size = UDim2.new(1, -(left + 10), 0, 13),
			TextColor3 = Gui.colors.muted,
			ZIndex = 94,
		})
		Cards.masterTextSize(hint, 11)

		local row: Context.Row = {
			entry = entry,
			root = root,
			hit = hit,
			icon = icon,
			title = title,
			marks = marks,
			hint = hint,
			choices = {},
			strokes = {},
			left = left,
		}

		if entry.kind == "toggle" or entry.kind == "flag" then
			local switch = Cards.switch(root, true)
			switch.frame.Position = UDim2.new(1, -10, 0, 20)
			row.switch = switch
		elseif entry.kind == "choice" and entry.options then
			addChoices(search, row, entry, entry.options)
		elseif entry.button or entry.dynamicButton then
			local button = smallButton(root, entry.button or "Set", "Action")

			if entry.kind == "key" and entry.keyName then
				local keyName = entry.keyName
				button.Font = Enum.Font.RobotoMono
				Tooltip.attach(
					button,
					"Change shortcut " .. Helpers.EMDASH .. " Click, then press the new keys.",
					scope
				)

				addRemove(search, row, keyName)
			elseif entry.kind == "mouse" then
				Tooltip.attach(
					button,
					"Change " .. Helpers.EMDASH .. " Go to this mouse action and set a new one.",
					scope
				)
			elseif entry.kind == "action" then
				Tooltip.attach(
					button,
					(entry.button or "Run") .. " " .. Helpers.EMDASH .. " " .. entry.hint .. ".",
					scope
				)
			else
				Tooltip.attach(button, "Open " .. Helpers.EMDASH .. " Go to this setting in its tab.", scope)
			end

			row.button = button
			scope:track(button.Activated:Connect(function()
				if search.active and button.Active and entry.set then
					entry.set(nil, button)
				end
			end))
		end

		local fix = smallButton(root, "Turn on", "Fix")
		fix.Visible = false
		Tooltip.attach(fix, "Fix " .. Helpers.EMDASH .. " Turn on what this setting needs first.", scope)
		row.fix = fix

		scope:track(fix.Activated:Connect(function()
			if not search.active or not entry.blocked then
				return
			end

			local _, _, repair = entry.blocked()
			if repair then
				repair()
			end
		end))

		if entry.example and search.port.examples.available(entry.example) then
			addExample(search, row, entry.example)
		end

		scope:track(hit.Activated:Connect(function()
			if not search.active or onChildControl(search, row) or not entry.set then
				return
			end

			if entry.blocked and (entry.blocked()) ~= nil then
				return
			end

			-- Choice rows and one-off actions need their own button; other rows
			-- act on a click anywhere in the row.
			if entry.kind ~= "choice" and entry.kind ~= "action" then
				entry.set(nil, row.button)
			end
		end))

		rows[entry.id] = row
		return row
	end
	search.makeRow = makeRow
end

return Rows
