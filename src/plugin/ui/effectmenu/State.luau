--!strict
-- What the menu remembers while it is open.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(menu: Context.Context)
	menu.rows = {}
	menu.rowIcons = {}
	menu.modeDots = {}
	menu.dialog = Confirm.get(menu.input)
	menu.presetRows = {}
	menu.shown = {}
	menu.opened, menu.destroyed, menu.epoch, menu.generation = false, false, 0, 0

	menu.selectedId, menu.subId, menu.subWire, menu.deleteId, menu.deleteWire =
		"classic", nil :: string?, nil :: string?, nil :: string?, nil :: string?

	menu.query, menu.message = "", ""
	menu.layout = nil
	menu.renderedDraft = nil
	menu.suppressText, menu.suppressBlur, menu.suspendBlur = false, false, false
	menu.busy, menu.jobKind, menu.queued = false, nil :: string?, nil :: Context.Intent?
	menu.freeze, menu.refreshPending = false, false
	menu.pressEnd = nil
	menu.held = nil

	-- A menu opened by dragging with the right button opens at the cursor instead of above the button.
	menu.openPoint = nil
	menu.quickBusy = false
	menu.dismissal = nil
	menu.jobs = {}
	menu.picturePass = false
	menu.renamed = nil

	menu.owner = { closed = false }
	menu.presentation, menu.holdMode = "List", false
	menu.holdBinder = nil
	menu.ringScope = nil
	menu.ring = nil
	menu.ringPage, menu.ringHover, menu.ringLocateCurrent = 1, 0, false
	menu.ringFit = 1
	menu.ringQuarter, menu.ringInnerHover, menu.ringFrame = 0, 0, 0
	menu.ringItems = {}

	menu.ringBase = nil
	menu.launcherKeyboard = nil
	menu.classicWarmImage = nil
	menu.classicPreload = nil
end

return State
