--!strict
-- Which buttons the left column shows, and their order.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Input = require(script.Parent.Parent.InputAdapter)
local RailLayout = require(script.Parent.Parent.Parent.editor.RailLayout)
local Context = require(script.Parent.Context)

local LeftColumnCard = {}

-- Creates the card.
function LeftColumnCard.create(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local input = window.input
	local invoke = window.invoke

	local railCard = window.card("Panel", "RailColumn", 258)
	Cards.label(railCard, "Left column", 0, 24)
	local columnRows: { [string]: TextButton } = {}
	window.columnRows = columnRows
	local columnLabels: { [string]: TextLabel } = {}
	window.columnLabels = columnLabels
	local columnPress: { [string]: (InputObject) -> boolean } = {}
	window.columnPress = columnPress

	do
		local symbols = {
			Curves = "CurveTab",
			Emitter = "EmitterTab",
			Texture = "Texture",
			Solo = "Solo",
			Select = "SelectEmitters",
			Paths = "Paths",
			New = "New",
		}

		local indicator = Gui.frame(railCard, {
			Name = "ColumnDrop",
			Size = UDim2.new(1, -16, 0, 2),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			Visible = false,
			ZIndex = 96,
		})

		for index, id in RailLayout.defaultOrder do
			local row = Gui.button(railCard, "", {
				Name = "Rail" .. id,
				Position = UDim2.fromOffset(8, 24 + (index - 1) * 28),
				Size = UDim2.new(1, -16, 0, 25),
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 93,
			})

			local label = Gui.label(row, {
				Text = id,
				Font = row.Font,
				TextSize = row.TextSize,
				Position = UDim2.fromOffset(29, 0),
				Size = UDim2.new(1, -57, 1, 0),
				ZIndex = row.ZIndex + 1,
				Interactable = false,
			})
			label:SetAttribute("PFXPressPassThrough", true)

			columnLabels[id] = label
			local icon = Icons.mount(row, symbols[id], Gui.colors.muted, 16)
			icon.Name, icon.Position = "ColumnIcon", UDim2.new(0, 14, 0.5, 0)

			local mark = Icons.mount(row, "Check", Gui.colors.accent, 16)
			mark.Name, mark.AnchorPoint, mark.Position =
				"ColumnVisible", Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0)

			columnRows[id] = row
			scope:track(row.Activated:Connect(function(event)
				if not input or (not Input.isButton(event, "Left") and not input:modalBlocked(row)) then
					invoke("RailVisibility", id)
				end
			end))

			local function press(event: InputObject): boolean
				if
					not input
					or not Input.isButton(event, "Left")
					or input.active
					or input:modified(event)
					or input:isBlocked(event, row)
					or not input:claimPress(event)
				then
					return false
				end

				local before = RailLayout.project(prefs.railOrder, prefs.railHidden)
				local from = assert(table.find(before.order, id), "Unknown left-column action")
				local start = input:position(railCard)
				local dragging = false

				local function destination(p: Vector2): number
					return math.clamp(from + math.round((p.Y - start.Y) / 28), 1, #before.order)
				end

				input:begin(event, row, function()
					dragging = true
					local target = destination(input:position(railCard))
					indicator.Position =
						UDim2.fromOffset(8, 23 + (target - 1) * 28 + (if target > from then 27 else 0))
					indicator.Visible = target ~= from
				end, function(cancel)
					indicator.Visible = false

					if cancel or not window.frame.Visible or window.page ~= "Panel" then
						return
					end

					local finish = input:position(railCard)
					if dragging or (finish - start).Magnitude >= 4 then
						if input:inside(railCard) then
							invoke(
								"RailReorder",
								{ from = from, target = destination(finish), before = before }
							)
						end
					elseif input:inside(row) then
						invoke("RailVisibility", id)
					end
				end, true)

				return true
			end

			columnPress[id] = press
			scope:track(row.InputBegan:Connect(press))
		end
	end

	local columnReset = Gui.button(railCard, "Restore default column", {
		Name = "RestoreColumn",
		Position = UDim2.fromOffset(8, 224),
		Size = UDim2.new(1, -16, 0, 26),
		ZIndex = 93,
	})
	window.columnReset = columnReset

	scope:track(columnReset.Activated:Connect(function()
		invoke("RailRestore")
	end))

	do
		local registry = Registry.of(railCard)
		if registry then
			for _, row in columnRows do
				registry:exclude(row, row.Text, "Helper")
			end

			registry:exclude(columnReset, columnReset.Text, "Helper")
		end
	end
end

return LeftColumnCard
