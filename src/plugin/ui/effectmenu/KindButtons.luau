--!strict
-- The rows for new effects, and the buttons of the menu.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Action = require(script.Parent.Parent.ActionLease)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local KindButtons = {}

-- Creates and connects the buttons.
function KindButtons.create(menu: Context.Context)
	local scope = menu.scope
	local available = menu.available
	local setMode = menu.setMode
	local rows = menu.rows
	local bindAction = menu.bindAction

	for _, option in menu.options do
		local control = Gui.button(
			menu.body,
			"",
			{ Name = "Create" .. option.kind, ZIndex = 76, AutoButtonColor = false }
		)
		Helpers.corner(control, 4)
		rows[option.kind] = control
		menu.rowIcons[option.kind] = Icons.mount(control, "Create" .. option.kind, Gui.colors.text, 16)

		local dot = Gui.frame(control, {
			Name = "SelectedStructure",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(6, 6),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			ZIndex = 78,
		})
		Gui.corner(dot, 3)

		menu.modeDots[option.kind] = dot
		menu.hint(control, option.label)

		-- While the right button is held from New, hovering a type switches it.
		scope:track(control.MouseEnter:Connect(function()
			if menu.held and menu.opened then
				menu.selectMode(option.kind)
			end
		end))

		local lease = Action.bind(control, scope, menu.input, function()
			return { owner = menu.owner, epoch = menu.epoch, revision = 0 }
		end, function()
			return menu.generation
		end, function()
			return menu.opened and not menu.busy
		end, function()
			if not available(option.kind) then
				return false
			end

			setMode(option.kind)
			menu.refresh()
			return true
		end)

		-- Native callbacks and tests use the same ActionLease; no synthetic input is generated.
		control:SetAttribute("Action", "Choose structure")

		if not lease then
			error("Creation structure action was not bound")
		end
	end

	bindAction(menu.plus, scope, "Plus")
	bindAction(menu.save, scope, "Save")
	bindAction(menu.cancel, scope, "Cancel")

	for _, action in { "Apply", "Rename", "Delete" } do
		bindAction(
			menu.subButtons[action],
			scope,
			if action == "Delete" then "ConfirmDelete" else action,
			function()
				return menu.subId, menu.subWire
			end
		)
	end

	menu.selectMode = function(kind: string): boolean
		if not rows[kind] or not available(kind) or menu.busy then
			return false
		end

		setMode(kind)
		menu.generation += 1
		menu.refresh()

		return true
	end
end

return KindButtons
