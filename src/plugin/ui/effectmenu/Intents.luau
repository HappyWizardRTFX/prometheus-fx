--!strict
-- Remembers what the user pressed, so a late answer cannot change another menu.
local Pictures = require(script.Parent.Parent.PresetPictures)
local Creator = require(script.Parent.Parent.Parent.studio.EffectCreator)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Intents = {}

-- Creates the functions that remember and check a press.
function Intents.create(menu: Context.Context)
	local getMode = menu.getMode
	local model = menu.model
	local name = menu.name

	menu.pictures = Pictures.new(menu.scope, function(image, state)
		local parent = image.Parent
		if parent and parent:IsA("Frame") and parent.Name == "PresetPicture" then
			parent.BackgroundTransparency = if state == "Loaded" then 1 else 0
		end
	end, menu.config.picturePort)

	local function current(intent: Context.Intent): boolean
		return not menu.destroyed
			and menu.opened
			and menu.widget.Enabled
			and menu.epoch == intent.epoch
			and getMode() == intent.kind
			and model.ports.context() == intent.context
			and model.ports.target() == intent.target
			and Helpers.sameSelection(intent.selection, model.ports.selection())
	end
	menu.current = current

	local function capture(action: string, id: string?, wire: string?): Context.Intent
		local base = if action == "Create" and menu.presentation == "Ring" then menu.ringBase else nil

		return {
			action = action,
			id = id,
			wire = wire,
			kind = getMode() :: Creator.Kind,
			epoch = menu.epoch,
			context = if base then base.context else model.ports.context(),
			target = if base then base.target else model.ports.target(),
			selection = table.clone(if base then base.selection else model.ports.selection()),
		}
	end
	menu.capture = capture

	local function itemFor(id: string): Context.Item?
		if id == "classic" then
			return { id = id, name = "Classic", readonly = false } :: Context.Item
		end

		local item = model.view and model.view.records[id]

		return if item
			then {
				id = item.id,
				name = item.name,
				wire = item.wire,
				readonly = item.readonly,
				problem = item.problem,
				group = if item.payload and item.payload.group then #item.payload.group.emitters else nil,
			}
			else nil
	end
	menu.itemFor = itemFor

	local function canCreate(item: Context.Item?, kind: string): boolean
		return item ~= nil and not item.readonly and (item.group == nil or kind ~= "Emitter")
	end
	menu.canCreate = canCreate

	local function focusName()
		if menu.opened and menu.editor.Visible and not menu.destroyed and not menu.busy then
			name:CaptureFocus()
			name.SelectionStart, name.CursorPosition = 1, #name.Text + 1
		end
	end
	menu.focusName = focusName
end

return Intents
