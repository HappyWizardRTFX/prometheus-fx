--!strict
-- The menu of one curve.
local PanelScale = require(script.Parent.Parent.PanelScale)
local SingleActionMenu = require(script.Parent.Parent.SingleActionMenu)
local Presets = require(script.Parent.Parent.Parent.editor.Presets)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local Action = require(script.Parent.Parent.ActionLease)
local Gui = require(script.Parent.Parent.Gui)
local Placement = require(script.Parent.Parent.PopoverPlacement)
local Context = require(script.Parent.Context)

local CardMenu = {}

-- Creates the menu of a curve.
function CardMenu.create(library: Context.Context)
	local overlays = library.overlays
	local input = library.input
	local ports = library.ports
	local menu = library.menu
	local choice = library.choice
	local current = library.current
	local closeMenu = library.closeMenu
	local read = library.read

	local function placeMenu()
		if PanelScale.logicalSize(overlays).X < 56 or PanelScale.logicalSize(overlays).Y < 36 then
			closeMenu()
			return
		end

		local rect = Placement.calculate(
			PanelScale.logicalSize(overlays),
			{ x = library.menuAnchor.X, y = library.menuAnchor.Y, width = 0, height = 0 },
			Vector2.new(SingleActionMenu.width(choice), SingleActionMenu.height)
		)
		menu.Position, menu.Size = UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.width, rect.height)
	end
	library.placeMenu = placeMenu

	local function openMenu(kind: string, id: string?)
		if library.busy or not ports.available() or not ports.settle() then
			return
		end

		local context = ports.context()
		if not read() or not current(context) then
			ports.message(library.rowError or "Curve library is unavailable")
			return
		end

		local label, action, enabled, reason =
			"Restore default curves", library.restore, true, "Restore built-ins; keep saved curves"

		if kind == "Save" then
			label, action = "Save curve", library.save
			local data, problem = library.makeData()
			enabled, reason = data ~= nil, problem or "Save the current Value curve"

			if data and library.duplicate(data) then
				enabled, reason = false, "Already in the row"
			elseif Library.count(library.model) >= Library.limit then
				enabled, reason = false, "At most 64 custom curves can be saved"
			end
		elseif kind == "Remove" and id then
			label, action = "Remove", function()
				return library.remove(id)
			end
		end

		if kind == "Remove" or kind == "Restore" then
			local mutate, expected = action, library.wire
			local entry = if id then Presets.describe(id) or library.model.records[id] else nil
			local deleting = kind == "Remove"
			action = function()
				return library.dialog.show(
					library.list,
					if deleting then "Delete this curve?" else "Restore the default curves?",
					if deleting
						then 'Remove "' .. (if entry then entry.name else "this curve") .. '" from the curve row.'
						else "Return built-in curves to their original order. Your saved curves stay in the row.",
					if deleting then "Delete curve" else "Restore curves",
					function(accepted)
						if not accepted then
							return true
						end

						if not read() or library.wire ~= expected then
							ports.message("The curve library changed. Reopen the action.")
							return false
						end

						return mutate()
					end,
					choice
				)
			end
		end

		library.menuGeneration += 1
		library.menuContext, library.menuAction = ports.context(), action
		choice.Text, choice.Active = label, enabled
		Gui.paint(choice, "TextColor3", if enabled then Gui.colors.text else Gui.colors.muted)
		choice:SetAttribute("Hint", reason)
		library.menuAnchor = input:position(overlays)

		library.shield.Visible = true
		placeMenu()
	end
	library.openMenu = openMenu

	library.menuLease = Action.bind(choice, library.scope, input, function()
		return library.menuContext
	end, function()
		return library.generation + library.menuGeneration
	end, function()
		return current(library.menuContext)
	end, function()
		local action = library.menuAction
		if not current(library.menuContext) or not action then
			closeMenu()
			return false
		end

		closeMenu()
		return action()
	end)
end

return CardMenu
