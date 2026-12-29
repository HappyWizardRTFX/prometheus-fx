--!strict
-- The compact layout of a small panel.
local RunService = game:GetService("RunService")
local Input = require(script.Parent.Parent.ui.InputAdapter)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local Gui = require(script.Parent.Parent.ui.Gui)
local PanelSizeInput = require(script.Parent.Parent.ui.PanelSizeInput)
local Context = require(script.Parent.Context)

local SmallPanel = {}

-- Creates the resize handles, the page menu and the scrolling of a small panel.
function SmallPanel.create(app: Context.Context)
	local scope = app.scope
	local panelRoot = app.panelRoot
	local view = app.view
	local panelUi = app.panelUi
	local input = app.input
	local snap = app.snap
	local menu = app.menu

	panelUi.sizeInput = PanelSizeInput.new(
		panelRoot,
		input,
		scope,
		function()
			return app.preferences.panelScale
		end,
		app.setPanelSize,
		function()
			return not app.typing()
				and not app.settings.frame.Visible
				and not menu.frame.Visible
				and not snap.frame.Visible
				and not app.creation.frame.Visible
		end
	)

	scope:track(view.root.InputBegan:Connect(function(event: InputObject)
		if not Input.isPress(event.UserInputType) or input:isBlocked(event, view.root) then
			return
		end

		local plain = not input:modified(event)
		task.defer(function()
			local s = app.controller.session
			if not plain or not s or next(s.selection) == nil or not input:claimPress(event) then
				return
			end

			if s.ending then
				s:settle()
			end

			s:select({}, nil)
		end)
	end))

	panelUi.inspectorResize = require(script.Parent.Parent.ui.InspectorResize).bind(
		view.root,
		view.fields[1].box.Parent :: GuiObject,
		input,
		scope,
		function(height)
			return app.settingsAction("InspectorHeight", height)
		end
	)

	panelUi.smallModules = require(script.Parent.Parent.ui.SmallModules).new(
		panelRoot,
		app.overlays,
		input,
		scope,
		function(name, event)
			if name == "Paths" then
				return if event then app.pathsPopup.toggle() else app.togglePaths()
			elseif name == "Solo" then
				return if event then app.pressSolo(event) else app.isolate("SoloGlobal")
			elseif name == "Select" then
				return app.selectEmitters.request(if event then "Recall" else "Parent")
			elseif name == "New" then
				if event then
					app.creation.press(
						event,
						PanelScale.logicalPosition(panelUi.smallModules.button, panelRoot)
							+ Vector2.new(17, 13)
					)
				else
					app.creation.open(
						nil,
						PanelScale.logicalPosition(panelUi.smallModules.button, panelRoot)
							+ Vector2.new(17, 26)
					)
				end

				return app.creation.isOpen()
			end

			return not event and app.switchModule(name, true)
		end
	)

	panelUi.bodyScroll = require(script.Parent.Parent.ui.BodyScroll).bind(
		view.body,
		app.graph.canvas,
		input,
		scope,
		function()
			view.overflow.close()
			menu.close()

			if snap.frame.Visible then
				snap.close(false)
			end
		end
	)
end

-- Switches between the ordinary and the compact layout.
function SmallPanel.connect(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local panelRoot = app.panelRoot
	local view = app.view
	local overlays = app.overlays
	local tabs = app.tabs
	local panelUi = app.panelUi
	local input = app.input

	do
		local Small = require(script.Parent.Parent.ui.SmallLayout)

		local applied = ""
		local pending, deferred = false, false

		local function evaluate()
			pending = false

			if app.cleaned then
				return
			end

			-- A geometry read can deliver a pending Immediate resize callback.
			-- Preserve an interaction that was live on entry through this pass.
			local busyBeforeMeasure = input.active or input:pressIsLive() or app.typing()
			local size = PanelScale.logicalSize(panelRoot)
			local width, height = size.X, size.Y

			local reserve = (if preferences.lifeStrip then 46 else 0)
				+ (
					if preferences.keyShapeBar
						then require(script.Parent.Parent.ui.PanelLayout).shapeHeight
						else 0
				)

			local count = #view.templates
			local fingerprint =
				string.format("%.4f %.4f %d %d %d", width, height, preferences.railWidth, count, reserve)
			if fingerprint == applied then
				deferred = false
				return
			end

			local margin = if panelUi.smallLayout then 8 else 0
			local active = not Small.normalWorks(
				width - margin,
				height - margin,
				preferences.railWidth,
				count,
				preferences.inspectorHeight,
				reserve
			)

			if
				active ~= panelUi.smallLayout
				and (busyBeforeMeasure or input.active or input:pressIsLive() or app.typing())
			then
				deferred = true
				return
			end

			deferred, applied = false, fingerprint

			if active == panelUi.smallLayout then
				return
			end

			app.closeOverlays(nil, nil, "Preserve")
			app.wheel.clearHover()
			panelUi.smallLayout = active
			panelRoot:SetAttribute("PFXSmallLayout", active)
			view.root:SetAttribute("PFXSmallLayout", active)
			app.render()
		end

		panelUi.evaluateSmall = evaluate

		panelUi.requestSmall = function()
			if not pending then
				pending = true
				task.defer(evaluate)
			end
		end

		scope:track(panelRoot:GetPropertyChangedSignal("AbsoluteSize"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("ShapeBar"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("LifeStrip"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("PFXTemplateCount"):Connect(panelUi.requestSmall))

		scope:track(RunService.Heartbeat:Connect(function()
			if deferred and not input.active then
				panelUi.requestSmall()
			end
		end))

		panelUi.requestSmall()
	end

	do
		local marker = Gui.frame(overlays, {
			Name = "PropertyTabDropLine",
			BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
			Visible = false,
			Interactable = false,
			ZIndex = 54,
		})

		for _, button in panelUi.buttons do
			scope:track(button.InputBegan:Connect(function(event)
				if
					not Input.isButton(event, "Left")
					or not input:snapshot(event, nil, button).ctrl
					or input:isBlocked(event, button)
					or input.active
					or not input:claimPress(event)
				then
					return
				end

				local from, to = button.LayoutOrder, button.LayoutOrder
				input:blockPress(event)

				input:begin(event, tabs, function()
					to, marker.Visible = from, false

					for _, target in panelUi.buttons do
						if input:inside(target) and target ~= button then
							to = target.LayoutOrder
							local p = PanelScale.logicalPosition(target, overlays)
							local size = PanelScale.logicalSize(target)
							marker.Position = UDim2.fromOffset(p.X + (if to > from then size.X else -1), p.Y)
							marker.Size = UDim2.fromOffset(2, size.Y)
							marker.Visible = true

							break
						end
					end
				end, function(cancel)
					marker.Visible = false

					if not cancel and to ~= from then
						local order = table.clone(preferences.propertyOrder)
						local moved = table.remove(order, from)
						if moved then
							table.insert(order, to, moved)
							preferences.propertyOrder = order
							app.savePreferences("Reorder property tabs")
							app.propertyLabels()
						end
					end
				end, true, nil, nil, tabs)
			end))
		end
	end
end

return SmallPanel
