--!strict
-- Draws the visible rows.
local Scope = require(script.Parent.Parent.Scope)
local Scale = require(script.Parent.Parent.PanelScale)
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Drawing = {}

-- Creates redraw.
function Drawing.create(quick: Context.Context)
	local parent = quick.parent
	local scope = quick.scope
	local input = quick.input
	local model = quick.model
	local ports = quick.ports
	local registry = quick.registry
	local timings = quick.timings
	local window = quick.window
	local main = quick.main
	local body = quick.body
	local empty = quick.empty
	local turnOn = quick.turnOn

	quick.redraw = function()
		if not quick.opened or not main.root.Visible or scope.destroyed then
			return
		end

		local started = os.clock()
		local epoch = if ports.epoch then ports.epoch() else nil
		local fresh = quick.observed ~= model.raw
			or quick.revision ~= registry.revision
			or epoch ~= quick.sourceEpoch
		if fresh then
			quick.rows, quick.observed, quick.revision, quick.sourceEpoch =
				model:rows(""), model.raw, registry.revision, epoch
			quick.windowFirst = -1
		end

		local prepared = os.clock()
		timings.poll = (prepared - started) * 1000
		local scopeLabel = if ports.scopeLabel then ports.scopeLabel() else nil
		main.title.Text = if scopeLabel then "Quick Favorites · " .. scopeLabel else "Quick Favorites"
		local maxWidth = math.max(200, Helpers.textWidth(main.title.Text, 13) + 20)

		if fresh then
			local currentWidths = {}

			for _, data in quick.rows do
				if not data.target or data.target.kind ~= "EffectPreset" then
					local title = data.title
					local width = currentWidths[title]
						or quick.titleWidths[title]
						or Helpers.textWidth(title, 15)
					currentWidths[title] = width
					maxWidth = math.max(maxWidth, width + 102)
				end
			end

			quick.titleWidths = currentWidths
			main.root:SetAttribute("PFXFavoritesWidth", math.min(maxWidth, 340))
		end

		local isEmpty = #quick.rows == 0
		local offerTurnOn = isEmpty
			and ports.turnOnQuickAdd ~= nil
			and Gestures.value("quickAdd", input.mouseSettings) == "Off"

		local height = if isEmpty
			then (if offerTurnOn then 124 else 94)
			else Helpers.headerHeight + 4 + math.min(#quick.rows, 16) * Helpers.rowHeight

		local w, h = quick.place(
			main,
			quick.anchor - Vector2.new(0, (Helpers.headerHeight + Helpers.rowHeight / 2) * main.factor.Scale),
			math.max(maxWidth, main.root:GetAttribute("PFXFavoritesWidth") or 200),
			height
		)

		body.Visible, empty.Visible = not isEmpty, isEmpty
		turnOn.Visible = offerTurnOn

		if isEmpty then
			local bind = Gestures.value("quickAdd", input.mouseSettings)
			empty.Text = if bind == "Off"
				then "Nothing here yet\nTurn on “Add to Quick Favorites” in Settings › Mouse"
				else "Nothing here yet\n"
					.. bind:gsub("%+", " + "):gsub("Right click", "right-click")
					.. " any button to add it"

			return
		end

		local viewport = math.max(1, h - Helpers.headerHeight - 4)
		body.Size, body.CanvasSize =
			UDim2.fromOffset(w - 8, viewport), UDim2.fromOffset(0, #quick.rows * Helpers.rowHeight)
		local offset = Scale.canvasPosition(body).Y
		local first = math.max(1, math.floor(offset / Helpers.rowHeight))
		local last = math.min(#quick.rows, math.ceil((offset + viewport) / Helpers.rowHeight) + 1)
		if first == quick.windowFirst and last == quick.windowLast then
			return
		end

		local mounting = os.clock()
		timings.layout = (mounting - prepared) * 1000
		quick.windowFirst, quick.windowLast = first, last

		for slot, cached in window do
			if cached.index < first or cached.index > last or cached.width ~= w then
				cached.button.Parent = quick.windowCache
				if cached.width ~= w then
					cached.scope:destroy()
					window[slot] = nil
				end
			end
		end

		for index = first, last do
			local data = quick.rows[index]
			data.selected = index == quick.selected
			local slot = 1 + (index - 1) % 18
			local cached = window[slot]
			local key = quick.keyText(data.command)

			local checked = data.command
					and data.command.kind == "toggle"
					and data.command.value
					and data.command.value(registry.context()) == true
				or false

			local appearance = table.concat({
				data.id,
				tostring(data.value),
				data.title,
				data.icon or "",
				data.thumbnail or "",
				tostring(data.thumbnailTint),
				tostring(data.gradientThumbnail),
				data.reason or "",
				tostring(data.current),
				tostring(data.allowed),
				tostring(data.submenu),
				tostring(checked),
				key,
			}, "\0")

			if cached and cached.appearance == appearance then
				for name, value in data do
					cached.data[name] = value
				end

				cached.index = index
				cached.button.Position = UDim2.fromOffset(0, (index - 1) * Helpers.rowHeight)
				cached.button.BackgroundTransparency = if data.selected then 0 else 1
				cached.button.Parent = body
			else
				if cached then
					cached.scope:destroy()
				end

				local own = Scope.new()
				local current = table.clone(data)
				local button: TextButton
				button = quick.row(body, own, w - 12, (index - 1) * Helpers.rowHeight, current, function()
					quick.choose(current)
				end, function(target)
					quick.contextMenu(
						{ id = current.id, value = current.value, title = current.title, eligible = true },
						Scale.logicalPosition(target, parent) + Vector2.new(0, Helpers.rowHeight),
						current
					)
				end, function()
					if current.submenu then
						quick.cancelChoiceTimer()
						quick.pendingChoice = task.delay(0.15, function()
							quick.pendingChoice = nil

							if
								quick.opened
								and button.Parent == body
								and not quick.source.root.Visible
								and not quick.item.root.Visible
							then
								quick.choose(
									current,
									Scale.logicalPosition(button, parent) + Vector2.new(w - 10, 0)
								)
							end
						end)
					end
				end)

				window[slot] = {
					button = button,
					scope = own,
					appearance = appearance,
					index = index,
					width = w,
					data = current,
				}
			end
		end

		timings.rows = (os.clock() - mounting) * 1000
	end

	scope:track(body:GetPropertyChangedSignal("CanvasPosition"):Connect(quick.redraw))
	scope:track(turnOn.Activated:Connect(function()
		local run = ports.turnOnQuickAdd
		if turnOn.Visible and run and run() then
			quick.redraw()
		end
	end))
end

return Drawing
