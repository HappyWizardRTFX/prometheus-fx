--!strict
-- Opens and closes the menu.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Context = require(script.Parent.Context)

local Opening = {}

-- Creates close and open.
function Opening.create(menu: Context.Context)
	local input = menu.input
	local config = menu.config
	local model = menu.model
	local shield = menu.shield
	local overlay = menu.overlay
	local frame = menu.frame
	local body = menu.body
	local search = menu.search
	local name = menu.name

	menu.close = function()
		menu.dialog.dismiss(frame)

		if menu.held then
			menu.held:Disconnect()
			menu.held = nil
		end

		if menu.dismissal then
			menu.dismissal:Disconnect()
			menu.dismissal = nil
		end

		menu.epoch += 1
		menu.generation += 1
		local wasOpen = menu.opened

		menu.opened, menu.freeze, menu.refreshPending, menu.queued = false, false, false, nil

		if menu.ringScope then
			menu.ringScope:destroy()
			menu.ringScope = nil
		end

		menu.ring, menu.ringBase, menu.ringItems, menu.ringHover = nil, nil, {}, 0
		menu.holdBinder = nil
		menu.ringQuarter, menu.ringInnerHover = 0, 0
		menu.openPoint = nil

		if menu.pressEnd then
			menu.pressEnd:Disconnect()
			menu.pressEnd = nil
		end

		menu.suppressBlur = true

		if name:IsFocused() then
			name:ReleaseFocus(false)
		end

		if search:IsFocused() then
			search:ReleaseFocus(false)
		end

		menu.suppressBlur = false
		frame.Visible, shield.Visible, overlay.Visible, menu.submenu.Visible = false, false, false, false
		menu.subId, menu.subWire, menu.deleteId, menu.deleteWire = nil, nil, nil, nil
		menu.pictures:clear()
		menu.removeRows()
		menu.renderedDraft, menu.layout, menu.message, menu.renamed = nil, nil, "", nil

		if wasOpen then
			model:dismiss()
		end

		-- A blur-save may finish before the outside press is released. Its
		-- existing InputAdapter fence survives popup teardown until native End.
		if not input.blockedButton then
			input:clearFence()
		end
	end

	local function open(
		errorMessage: string?,
		at: Vector2?,
		variant: string?,
		holding: boolean?,
		bindHold: (() -> boolean)?
	)
		if menu.destroyed or menu.scope.destroyed or menu.busy then
			return
		end

		local left = "List"

		if config.newMenus then
			left = config.newMenus()
		end

		local chosen = variant or left
		local extent = PanelScale.logicalSize(menu.host)
		if chosen == "Ring" and math.min(extent.X, extent.Y) < 252 * 0.6 then
			chosen = "List"
		end

		if chosen == "Off" then
			return
		end

		if menu.opened then
			menu.close()
		end

		menu.beforeOpen()
		menu.presentation, menu.holdMode = if chosen == "Ring" then "Ring" else "List", holding == true
		menu.holdBinder = bindHold
		menu.openPoint = at
		menu.epoch += 1
		menu.generation += 1

		menu.query, menu.message, menu.selectedId = "", errorMessage or "", "classic"
		menu.suppressText = true
		search.Text = ""
		menu.suppressText = false
		body.CanvasPosition, menu.list.CanvasPosition = Vector2.zero, Vector2.zero
		menu.opened = true

		if bindHold and not bindHold() then
			menu.close()
			return
		end

		body.Visible = menu.presentation == "List"
		frame.BackgroundTransparency, menu.frameStroke.Enabled =
			if menu.presentation == "Ring" then 1 else 0, menu.presentation == "List"

		menu.ringPage, menu.ringHover, menu.ringLocateCurrent = 1, 0, true
		menu.ringQuarter, menu.ringInnerHover = 0, 0
		menu.ringBase = if menu.presentation == "Ring" then menu.capture("Create") else nil

		-- Assemble the Classic row with its source before exposing the List menu.
		if menu.presentation == "List" then
			menu.refresh()
		end

		shield.Visible, overlay.Visible = true, true
		local ownEpoch = menu.epoch
		model:open()

		if not menu.opened or ownEpoch ~= menu.epoch or menu.destroyed then
			return
		end

		menu.selectedId = if model.view then model.view.current else "classic"
		menu.ringLocateCurrent = true

		if errorMessage then
			model.message = errorMessage
		end

		menu.refresh()
		menu.showId(menu.selectedId)
	end
	menu.open = open
end

return Opening
