--!strict
-- Draws the ring.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Scope = require(script.Parent.Parent.Scope)
local Input = require(script.Parent.Parent.InputAdapter)
local Action = require(script.Parent.Parent.ActionLease)
local RingView = require(script.Parent.Parent.RingMenuView)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Context = require(script.Parent.Context)

local RingDrawing = {}

-- Creates renderRing.
function RingDrawing.create(menu: Context.Context)
	local input = menu.input
	local options = menu.options
	local available = menu.available
	local getMode = menu.getMode
	local model = menu.model
	local host = menu.host
	local frame = menu.frame
	local current = menu.current
	local itemFor = menu.itemFor
	local open = menu.open
	local ringAt = menu.ringAt

	menu.renderRing = function()
		if not menu.ring then
			local ownScope = Scope.new()
			menu.ringScope = ownScope

			local ok, view =
				pcall(RingView.new, frame, ownScope, menu.config.appearance or Preferences.load(nil, 0.01))
			if not ok then
				ownScope:destroy()
				menu.ringScope = nil
				menu.presentation = "List"
				menu.holdMode = false
				menu.refresh()

				return
			end

			menu.ring = view
			local ownRing, ownEpoch = menu.ring, menu.epoch
			local intent: Context.Intent? = nil
			local pressedFamily: string?, pressedIndex: number?
			ownRing.lease = Action.bind(
				ownRing.canvas,
				ownScope,
				input,
				function()
					return { owner = menu.owner, epoch = menu.epoch, revision = 0, keyId = "RingCreate" }
				end,
				function()
					return if intent and current(intent) then menu.generation else -1
				end,
				function(isRight)
					if isRight or menu.holdMode or menu.busy or not menu.opened or menu.ring ~= ownRing then
						return false
					end

					local point = input:position(host)
					local family, index = ringAt(point)
					if family == "Center" or family == nil then
						menu.close()
						return false
					end

					if not menu.ringPoint(point) then
						return false
					end

					local item = itemFor(if model.view then model.view.current else "classic")
					if not item or not menu.canCreate(item, getMode()) then
						return false
					end

					local selected = menu.capture("Create", item.id, item.wire)
					intent = selected
					pressedFamily, pressedIndex = family, index

					return current(selected)
				end,
				function()
					return intent ~= nil and menu.submit(intent)
				end,
				nil,
				function(event)
					return Input.isButton(event, "Left")
				end,
				nil,
				function()
					if not menu.opened or menu.ring ~= ownRing then
						return false
					end

					local family, index = ringAt(input:position(host))
					if family == "Center" or family == nil then
						menu.close()
						return false
					end

					return intent ~= nil
						and family == pressedFamily
						and index == pressedIndex
						and available(intent.kind)
				end
			)

			local ringSurfaces: { Instance } = { ownRing.root }

			for _, descendant in ownRing.root:GetDescendants() do
				if descendant:IsA("GuiObject") and descendant.Interactable then
					table.insert(ringSurfaces, descendant)
				end
			end

			for _, surface in ringSurfaces do
				if surface:IsA("GuiObject") then
					ownScope:track(surface.InputChanged:Connect(function(event)
						if not ownScope.destroyed and menu.epoch == ownEpoch and menu.ring == ownRing then
							menu.wheel(event)
						end
					end))

					if menu.anchor then
						ownScope:track(surface.InputBegan:Connect(function(event)
							if menu.launcherKeyboard and not ownScope.destroyed then
								menu.launcherKeyboard(event)
							end
						end))
					end
				end
			end

			local previous: Vector2? = nil
			local previousPosition: Vector2? = nil
			ownScope:track(game:GetService("RunService").Heartbeat:Connect(function()
				menu.ringFrame += 1

				if
					ownScope.destroyed
					or not menu.opened
					or menu.epoch ~= ownEpoch
					or menu.ring ~= ownRing
				then
					return
				end

				local point, position = input:position(host), PanelScale.logicalPosition(frame, host)
				if point ~= previous or position ~= previousPosition then
					previous, previousPosition = point, position
					menu.ringPoint(point)
				end
			end))
		end

		if menu.ringLocateCurrent then
			for index, item in menu.shown do
				if model.view and item.id == model.view.current then
					menu.ringPage = math.floor((index - 1) / 8) + 1
					break
				end
			end

			menu.ringLocateCurrent = false
		end

		local pages = math.max(1, math.ceil(#menu.shown / 8))
		menu.ringPage = math.clamp(menu.ringPage, 1, pages)
		menu.ringItems = {}

		for index = (menu.ringPage - 1) * 8 + 1, math.min(menu.ringPage * 8, #menu.shown) do
			table.insert(menu.ringItems, menu.shown[index])
		end

		if not menu.ringItems[menu.ringHover] then
			menu.ringHover = 0
		end

		local availability = {}

		for index, option in options do
			availability[index] = available(option.kind)
		end

		local pointed = menu.ringItems[menu.ringHover]
			or itemFor(if model.view then model.view.current else "classic")
		local disabled = menu.ringQuarter > 0 and not availability[menu.ringQuarter]
		local structure = options[if menu.ringQuarter > 0 then menu.ringQuarter else 1].label
		local ringCaption = if disabled
			then "Select a Part or Attachment first"
			elseif
				pointed
				and pointed.group
				and getMode() == "Emitter"
			then "Select a structure with a Part or Attachment for a Group preset"
			else structure .. " · " .. (if pointed then pointed.name else "Classic")

		local height = menu.ring.paint({
			quarter = menu.ringQuarter,
			inner = menu.ringInnerHover,
			outer = menu.ringHover,
			items = menu.ringItems,
			page = menu.ringPage,
			pages = pages,
			caption = if menu.message ~= "" then menu.message else ringCaption,
			available = availability,
			current = if model.view then model.view.current else "classic",
		})

		local size = PanelScale.logicalSize(host)
		menu.ringFit = math.min(1, size.X / 252, size.Y / 252)
		if menu.ringFit < 0.6 then
			open(nil, menu.openPoint, "List", menu.holdMode, menu.holdBinder)
			return
		end

		-- Reserve the live caption and, when present, the page dots below the fan.
		menu.ringFit = math.min(menu.ringFit, size.Y / height)
		if menu.ringFit < 0.6 then
			open(nil, menu.openPoint, "List", menu.holdMode, menu.holdBinder)
			return
		end

		menu.ring.scale.Scale = menu.ringFit

		local anchorPoint = menu.openPoint
			or (PanelScale.logicalPosition(menu.button, host) + PanelScale.logicalSize(menu.button) / 2)

		local w, h = 244 * menu.ringFit, height * menu.ringFit
		local padX, padY = math.min(4, (size.X - w) / 2), math.min(4, (size.Y - h) / 2)
		frame.Size = UDim2.fromOffset(w, h)
		frame.Position = UDim2.fromOffset(
			math.clamp(anchorPoint.X - 122 * menu.ringFit, padX, math.max(padX, size.X - w - padX)),
			math.clamp(anchorPoint.Y - 122 * menu.ringFit, padY, math.max(padY, size.Y - h - padY))
		)
		frame.Visible, menu.ring.root.Visible, menu.ring.canvas.Active =
			true, true, not menu.busy and not menu.holdMode

		menu.refreshRingPictures()
	end
end

return RingDrawing
