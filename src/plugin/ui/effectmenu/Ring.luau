--!strict
-- The ring of presets that opens while the button is held.
local Input = require(script.Parent.Parent.InputAdapter)
local Creator = require(script.Parent.Parent.Parent.studio.EffectCreator)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Ring = {}

-- Moves through the ring and turns its pages.
function Ring.create(menu: Context.Context)
	local widget = menu.widget
	local model = menu.model
	local pictures = menu.pictures

	menu.ringPoint = function(point: Vector2): boolean
		if not menu.opened or not menu.ring or menu.busy or menu.presentation ~= "Ring" then
			return false
		end

		local family, index = menu.ringAt(point)
		local hover = if family == "Outer" and index and menu.ringItems[index] then index else 0
		local innerHover = if family == "Inner" and index then index else 0
		local changed = hover ~= menu.ringHover or innerHover ~= menu.ringInnerHover

		menu.ringHover = hover
		menu.ringInnerHover = innerHover
		local accepted = false

		if family == "Inner" and index then
			changed = changed or menu.ringQuarter ~= index
			menu.ringQuarter = index
			local kind = menu.options[index].kind
			accepted = menu.available(kind)
			if accepted and menu.getMode() ~= kind then
				menu.selectMode(kind)
				changed = true
			end
		elseif hover > 0 then
			local item = menu.ringItems[hover]
			local old = model.view and model.view.current
			accepted = menu.pointPreset(item.id)
			changed = changed or (model.view ~= nil and model.view.current ~= old)
		end

		if changed then
			menu.generation += 1
			menu.renderRing()
		end

		return accepted
	end

	menu.refreshRingPictures = function()
		if not menu.opened or menu.presentation ~= "Ring" or not menu.ring or not widget.Enabled then
			return
		end

		local ownRing, ownEpoch, ownPage = menu.ring, menu.epoch, menu.ringPage
		for index, slot in ownRing.slots do
			local item = menu.ringItems[index]
			if item and item.id == "classic" then
				pictures:remove(slot.picture)
				local uri, tint = model:picture("classic")
				slot.picture:SetAttribute("PFXUserColor", true)

				if slot.picture.Image ~= uri then
					slot.picture.Image = uri
				end

				slot.picture.ImageColor3, slot.picture.Visible = tint, uri ~= ""
			elseif item then
				if pictures:state(slot.picture) == "Off" then
					slot.picture.Image, slot.picture.Visible = "", false
				end

				local uri, tint = model:picture(item.id)
				pictures:set(slot.picture, item.id, uri, tint, ownEpoch, function()
					local currentItem = menu.itemFor(item.id)

					return menu.opened
						and not menu.destroyed
						and widget.Enabled
						and menu.epoch == ownEpoch
						and menu.ring == ownRing
						and menu.ringPage == ownPage
						and menu.ringItems[index] == item
						and currentItem ~= nil
						and currentItem.wire == item.wire
						and menu.ringBase ~= nil
						and menu.ringBase.context == model.ports.context()
						and menu.ringBase.target == model.ports.target()
						and Helpers.sameSelection(menu.ringBase.selection, model.ports.selection())
				end)
			else
				pictures:remove(slot.picture)
				slot.picture.Image, slot.picture.Visible = "", false
			end
		end
	end

	local wheelSeen: { [InputObject]: { frame: number, position: Vector3 } } = setmetatable(
		{},
		{ __mode = "k" }
	) :: any

	menu.wheel = function(event: InputObject): boolean
		if
			not menu.opened
			or menu.presentation ~= "Ring"
			or event.UserInputType ~= Enum.UserInputType.MouseWheel
		then
			return false
		end

		if menu.holdMode and not menu.held then
			return false
		end

		local previous = wheelSeen[event]
		if previous and previous.frame == menu.ringFrame and previous.position == event.Position then
			return true
		end

		wheelSeen[event] = { frame = menu.ringFrame, position = event.Position }
		local pages = math.max(1, math.ceil(#menu.shown / 8))
		local nextPage = math.clamp(menu.ringPage - math.sign(Input.wheelDelta(event)), 1, pages)
		if nextPage ~= menu.ringPage and not menu.busy then
			menu.ringPage, menu.ringHover = nextPage, 0
			menu.generation += 1
			menu.refresh()
			menu.ringPoint(menu.input:position(menu.host))
		end

		return true
	end
end

-- Creates the chosen effect when the button is released.
function Ring.createRelease(menu: Context.Context)
	local getMode = menu.getMode
	local model = menu.model
	local jobs = menu.jobs
	local capture = menu.capture
	local itemFor = menu.itemFor
	local canCreate = menu.canCreate

	-- Releasing over a type creates the highlighted preset with that structure;
	-- Release outside cancels creation while retaining the pointed preset.
	menu.releaseAt = function(point: Vector2, cancelled: boolean): boolean
		if not menu.opened or menu.destroyed or menu.busy then
			return false
		end

		if cancelled then
			menu.close()
			return false
		end

		if menu.presentation == "Ring" then
			local family = menu.ringAt(point)
			if (family ~= "Inner" and family ~= "Outer") or not menu.ringPoint(point) then
				menu.close()
				return false
			end

			local item = itemFor(if model.view then model.view.current else "classic")
			return item ~= nil
				and canCreate(item, getMode())
				and menu.submit(capture("Create", item.id, item.wire))
		end

		local kind = menu.atPoint(point)
		if kind then
			if not menu.selectMode(kind) then
				return false
			end

			local id = if model.view then model.view.current else "classic"
			local item = itemFor(id)
			return item ~= nil
				and canCreate(item, getMode())
				and menu.submit(capture("Create", item.id, item.wire))
		end

		local row = menu.presetAt(point)
		if row then
			return menu.submit(capture("Create", row.id, row.item.wire))
		end

		menu.close()
		return false
	end

	-- The middle button creates the current type with the current preset, no menu.
	local function createLast(): boolean
		-- One MMB creation at a time and one per frame: a press that arrives twice in the
		-- same frame must not create twice or open the "operation already active" menu.
		if menu.destroyed or menu.busy or menu.opened or menu.quickBusy then
			return false
		end

		local enabled, reason = menu.available(getMode())
		if not enabled then
			menu.open(reason)
			return false
		end

		local kind: Creator.Kind = getMode() :: any
		local currentId = if model.view then model.view.current else "classic"
		local record = if model.view then model.view.records[currentId] else nil
		local wire = if record then record.wire else nil

		menu.quickBusy = true
		local worker = coroutine.create(function()
			pcall(menu.config.create, kind, currentId, wire)
			task.wait()
			menu.quickBusy = false
			jobs[coroutine.running()] = nil
		end)
		jobs[worker] = true

		task.spawn(worker)
		return true
	end
	menu.createLast = createLast
end

return Ring
