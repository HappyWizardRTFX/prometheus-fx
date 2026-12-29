--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Tokens = require(script.Parent.DesignTokens)
local TextService = game:GetService("TextService")
local Content = require(script.Parent.HelpContent)
local ContentView = require(script.Parent.TooltipContentView)

local Tooltip = {}

export type Clock = { now: () -> number, after: (number, () -> ()) -> () -> () }
export type Entry = { enter: () -> (), leave: () -> (), press: () -> () }

export type Controller = {
	frame: Frame,
	caret: Frame,
	register: (GuiObject, string, Scope.Scope?, ((boolean) -> ())?) -> Entry,
	hide: (boolean?) -> (),
	clear: () -> (),
	setStyle: (string) -> (),
	setFilter: ((GuiObject) -> boolean) -> (),
	setEnabled: (boolean) -> (),
	gestureSource: (() -> { [string]: string }) -> (),
	badge: (GuiObject, string, number?) -> (),
}

local registry: { [GuiBase2d]: Controller } = {}

-- Active value ladders (MMB step ladder) block every hint until released.
local blockers: { [any]: boolean } = {}
local defaultClock: Clock = {
	now = os.clock,

	after = function(seconds, work)
		local thread = task.delay(seconds, work)
		return function()
			pcall(task.cancel, thread)
		end
	end,
}

function Tooltip.get(host: GuiBase2d): Controller?
	return registry[host]
end

local pendingAutoPaints: { [GuiObject]: (boolean) -> () } = setmetatable({}, { __mode = "k" }) :: any
local pendingAutoScopes: { [GuiObject]: Scope.Scope } = setmetatable({}, { __mode = "k" }) :: any
function Tooltip.attach(
	target: GuiObject,
	fallback: string,
	owner: Scope.Scope?,
	paintHover: ((boolean) -> ())?
)
	target:SetAttribute("Hint", fallback)
	target:SetAttribute("PFXAutoHint", true)

	if paintHover then
		pendingAutoPaints[target] = paintHover
	end

	if owner then
		pendingAutoScopes[target] = owner
	end

	local function tryBind(): boolean
		local cursor: Instance? = target
		while cursor do
			local controller = if cursor:IsA("GuiBase2d") then registry[cursor] else nil
			if controller then
				controller.register(
					target,
					(target:GetAttribute("Hint") :: string?) or fallback,
					owner,
					paintHover
				)

				return true
			end

			cursor = cursor.Parent
		end

		return false
	end

	if tryBind() then
		return
	end

	local link: RBXScriptConnection? = nil
	link = target.AncestryChanged:Connect(function()
		if tryBind() and link then
			link:Disconnect()
			link = nil
		end
	end)

	if owner then
		owner:track(link :: RBXScriptConnection)
	else
		target.Destroying:Once(function()
			if link then
				link:Disconnect()
				link = nil
			end
		end)
	end
end

function Tooltip.gestures(
	target: GuiObject,
	zone: string,
	title: string,
	scope: Scope.Scope,
	paintHover: ((boolean) -> ())?
)
	target:SetAttribute("PFXGestureZone", zone)
	local cursor: Instance? = target
	while cursor do
		local controller = if cursor:IsA("GuiBase2d") then registry[cursor] else nil
		if controller then
			controller.register(target, (target:GetAttribute("Hint") :: string?) or title, scope, paintHover)
			return
		end

		cursor = cursor.Parent
	end
end

function Tooltip.hideHost(host: GuiBase2d, restartDelay: boolean?)
	local controller = registry[host]
	if controller then
		controller.hide(restartDelay)
	end
end

-- Hides every hint immediately and keeps them hidden while any token is active.
-- Releasing the last token restarts the normal delay for the hovered control.
function Tooltip.suppress(token: any, active: boolean)
	if active then
		if blockers[token] then
			return
		end

		blockers[token] = true

		for _, controller in registry do
			controller.hide(false)
		end

		return
	end

	if not blockers[token] then
		return
	end

	blockers[token] = nil

	if next(blockers) == nil then
		for _, controller in registry do
			controller.hide(true)
		end
	end
end

function Tooltip.suppressed(): boolean
	return next(blockers) ~= nil
end

function Tooltip.new(
	host: GuiBase2d,
	scope: Scope.Scope,
	injected: Clock?,
	mousePosition: (() -> Vector2)?
): Controller
	local existing = registry[host]
	if existing then
		return existing
	end

	local clock = injected or defaultClock
	local mouseSource: (() -> { [string]: string })? = nil

	local extent = Gui.frame(host, {
		Name = "TooltipExtent",
		BackgroundTransparency = 1,
		Visible = false,
		Interactable = false,
		Size = UDim2.fromOffset(48, 30),
		ZIndex = 99,
	})
	scope:own(extent)

	local shadowOffset = Vector2.new(1.5, 2)
	local shadowWidth = math.ceil(shadowOffset.X)

	local shadow = Gui.frame(extent, {
		Name = "Shadow",
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0.75,
		Interactable = false,
		ZIndex = 98,
	})
	Gui.corner(shadow, 4)

	local body = Gui.frame(extent, {
		Name = "Tooltip",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		Size = UDim2.fromOffset(48, 22),
		ZIndex = 100,
		Interactable = false,
	})
	Gui.corner(body, 4)
	Gui.stroke(body, Gui.tint("border", Gui.colors.border), 1)

	scope:own(body)
	local refreshContent: () -> () = function() end
	local reflow: thread? = nil
	local function requestReflow()
		if reflow or scope.destroyed then
			return
		end

		reflow = task.defer(function()
			reflow = nil

			if not scope.destroyed then
				refreshContent()
			end
		end)
	end

	local content = ContentView.new(body, scope, requestReflow)
	local caret = Gui.frame(extent, {
		Name = "Caret",
		Visible = false,
		Size = UDim2.fromOffset(10, 10),
		Rotation = 45,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 99,
		Interactable = false,
	})

	local generation, enabled, badgeUntil = 0, true, 0
	local cancel: (() -> ())? = nil
	local autoHideCancel: (() -> ())? = nil
	local dismissedTarget: GuiObject? = nil
	local hovered: GuiObject? = nil
	local current: GuiObject? = nil
	local currentValue = ""
	local currentBadge = false
	local currentPointer: Vector2? = nil
	local currentSignature: any = nil

	local bodyHovered = false
	local filter: ((GuiObject) -> boolean)? = nil
	local entries: { [GuiObject]: Entry } = {}
	local hoveredStroke: UIStroke? = nil
	local hoveredPaint: ((boolean) -> ())? = nil
	local hoverConnections: { RBXScriptConnection } = {}
	local function unwatchHover()
		for _, connection in hoverConnections do
			connection:Disconnect()
		end

		table.clear(hoverConnections)
	end

	local function cancelDelay()
		if cancel then
			cancel()
			cancel = nil
		end
	end

	local function cancelAutoHide()
		if autoHideCancel then
			autoHideCancel()
			autoHideCancel = nil
		end
	end

	local function allowed(target: GuiObject): boolean
		if
			target:GetAttribute("HintSuppressed") == true
			or next(blockers) ~= nil
			or scope.destroyed
			or not enabled
			or target.Parent == nil
			or (filter and not filter(target))
		then
			return false
		end

		local ancestor: Instance? = target
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end

			if ancestor:IsA("LayerCollector") and not ancestor.Enabled then
				return false
			end

			ancestor = ancestor.Parent
		end

		return true
	end

	local function hide()
		generation += 1
		cancelDelay()
		cancelAutoHide()
		extent.Visible, body.Visible, caret.Visible = false, false, false
		badgeUntil = 0
		bodyHovered = false

		current = nil
		currentPointer, currentSignature = nil, nil
	end

	local function clear()
		hide()
		dismissedTarget = nil
		unwatchHover()

		if hoveredStroke then
			hoveredStroke.Enabled = false
		end

		if hoveredPaint then
			hoveredPaint(false)
			hoveredPaint = nil
		end

		hoveredStroke = nil
		hovered = nil
	end

	local function hideText()
		hide()

		if hovered and not allowed(hovered) then
			clear()
		end
	end

	local function watchHover(target: GuiObject, border: UIStroke?)
		unwatchHover()

		-- Only the currently hovered control needs listeners for selection changes.
		local surface = if border then border.Parent else nil
		if surface and border then
			local function refresh()
				if hovered ~= target then
					return
				end

				local visible = target.Interactable
					and (target.Active or target:IsA("TextBox"))
					and target:GetAttribute("Disabled") ~= true

				for _, sibling in surface:GetChildren() do
					if
						sibling:IsA("UIStroke")
						and sibling ~= border
						and sibling.Enabled
						and sibling.Transparency < 1
					then
						visible = false
						break
					end
				end

				border.Enabled = visible
			end

			local function watch(child: Instance)
				if child:IsA("UIStroke") and child ~= border then
					for _, property in { "Enabled", "Transparency" } do
						table.insert(
							hoverConnections,
							child:GetPropertyChangedSignal(property):Connect(refresh)
						)
					end

					refresh()
				end
			end

			for _, child in surface:GetChildren() do
				watch(child)
			end

			table.insert(hoverConnections, surface.ChildAdded:Connect(watch))
			table.insert(hoverConnections, surface.ChildRemoved:Connect(refresh))
			table.insert(hoverConnections, target:GetPropertyChangedSignal("Active"):Connect(refresh))
			table.insert(hoverConnections, target:GetPropertyChangedSignal("Interactable"):Connect(refresh))
			table.insert(hoverConnections, target:GetAttributeChangedSignal("Disabled"):Connect(refresh))
			refresh()
		end

		local function validate()
			if hovered == target and not allowed(target) then
				clear()
			end
		end

		local ancestor: Instance? = target
		while ancestor do
			if ancestor:IsA("GuiObject") then
				table.insert(hoverConnections, ancestor:GetPropertyChangedSignal("Visible"):Connect(validate))
			elseif ancestor:IsA("LayerCollector") then
				table.insert(hoverConnections, ancestor:GetPropertyChangedSignal("Enabled"):Connect(validate))
			end

			ancestor = ancestor.Parent
		end

		table.insert(
			hoverConnections,
			target.AttributeChanged:Connect(function(name)
				if name == "Hint" or name == "HintContent" or name == "HintTitle" then
					requestReflow()
				end
			end)
		)

		table.insert(hoverConnections, target:GetPropertyChangedSignal("AbsoluteSize"):Connect(requestReflow))
		table.insert(
			hoverConnections,
			target:GetPropertyChangedSignal("AbsolutePosition"):Connect(requestReflow)
		)
	end

	local function show(target: GuiObject, value: string, badge: boolean?, reflowing: boolean?)
		if not allowed(target) or value == "" then
			return
		end

		local context: GuiBase2d = host
		local ancestor: Instance? = target.Parent
		while ancestor and ancestor ~= host do
			if ancestor:IsA("Frame") and ancestor.Name == "Settings" then
				context = ancestor
				break
			end

			ancestor = ancestor.Parent
		end

		if extent.Parent ~= context then
			extent.Parent = context
		end

		local hostSize = PanelScale.logicalSize(context)
		local point = PanelScale.logicalPosition(target, context)
		local targetSize = PanelScale.logicalSize(target, context)

		if not reflowing or not currentPointer then
			currentPointer = if mousePosition
				then mousePosition()
				else PanelScale.fromLocal(point + targetSize / 2, context)
		end

		local mouse = PanelScale.toLocal(currentPointer :: Vector2, context)
		local centered = target:GetAttribute("PFXCenterHint") == true
		local middle = if centered or targetSize.X < 16
			then point.X + targetSize.X / 2
			else math.clamp(mouse.X, point.X + 8, point.X + targetSize.X - 8)

		local tall = PanelScale.logicalSize(target).Y > 40
		local model = if badge then Content.fromText(value) else Content.read(target, value)
		local zone = target:GetAttribute("PFXGestureZone")
		if not badge and type(zone) == "string" and zone ~= "" then
			Content.gestureRows(model, zone, if mouseSource then mouseSource() else {})
		end

		local signature = if badge then value else target:GetAttribute("HintContent") or value
		if current ~= target or currentSignature ~= signature then
			content.scroll.CanvasPosition = Vector2.zero
		end

		local widthLimit = math.max(1, math.min(Content.style.maximumWidth, hostSize.X - 8 - shadowWidth))
		local simple = #model.paragraphs == 0 and #model.rows == 0 and model.footer == nil
		content.title.TextXAlignment = if centered or simple
			then Enum.TextXAlignment.Center
			else Enum.TextXAlignment.Left

		local shortcut = simple and not badge and target:GetAttribute("PFXShortcutHint") == true
		local requested = widthLimit

		if not shortcut then
			local measured = TextService:GetTextSize(
				model.title,
				content.title.TextSize,
				-- The SemiBold caption needs a wider synchronous measure for the wheel badge.
				Enum.Font.GothamBold,
				Vector2.new(math.max(1, widthLimit - 16), 1000)
			)
			requested = model.width or math.ceil(measured.X) + Content.style.padding * 2
		end

		local size =
			content.render(model, math.min(widthLimit, requested), math.max(22, hostSize.Y - 16), shortcut)
		local width = size.X

		body.Interactable, extent.Interactable =
			content.scroll.ScrollingEnabled, content.scroll.ScrollingEnabled

		local height = size.Y
		local above = tall or point.Y - 7 - height >= 4
		local inset = if above then 0 else 8
		local extentWidth = width + shadowWidth
		local extentHeight = height + math.max(8, inset + shadowOffset.Y)
		local x = math.clamp(middle - width / 2, 4, math.max(4, hostSize.X - extentWidth - 4))

		local y = if tall
			then mouse.Y - 12 - height
			elseif above then point.Y - 7 - height
			else point.Y + targetSize.Y + 7
		y = math.clamp(y, 4, math.max(4, hostSize.Y - extentHeight + inset - 4))
		extent.Position = UDim2.fromOffset(x, y - inset)

		-- An odd native text width at 200% needs half a logical unit. Integer
		-- offsets round that away, so fit the body within its integral extent.
		extent.Size = UDim2.fromOffset(math.ceil(extentWidth), math.ceil(extentHeight))
		body.Size = if shortcut
			then UDim2.fromScale(width / math.ceil(extentWidth), height / math.ceil(extentHeight))
			else UDim2.fromOffset(width, height)
		body.Position = UDim2.fromOffset(0, inset)
		shadow.Size, shadow.Position = body.Size, UDim2.fromOffset(shadowOffset.X, inset + shadowOffset.Y)

		caret.Position = UDim2.fromOffset(
			math.clamp(middle - x, 10, math.max(10, width - 10)),
			inset + (if above then height else 0)
		)

		current = target
		currentValue, currentBadge = value, badge == true
		currentSignature = signature
		body.Visible, caret.Visible = true, true
		extent.Visible = true

		if not badge and not reflowing then
			cancelAutoHide()

			if not content.scroll.ScrollingEnabled then
				local shownToken = generation
				autoHideCancel = clock.after(Tokens.timing.tooltipAutoHide, function()
					autoHideCancel = nil

					if generation == shownToken and current == target and not currentBadge then
						dismissedTarget = target
						hideText()
					end
				end)
			end
		end
	end

	refreshContent = function()
		if current and body.Visible then
			show(current, currentValue, currentBadge, true)
		end
	end

	scope:track(body.MouseEnter:Connect(function()
		bodyHovered = true

		if content.scroll.ScrollingEnabled and clock.now() >= badgeUntil then
			cancelDelay()
		end
	end))

	scope:track(body.MouseLeave:Connect(function()
		bodyHovered = false

		if not hovered and clock.now() >= badgeUntil then
			hide()
		end
	end))

	local controller: Controller
	controller = {
		frame = body,
		caret = caret,

		hide = function(restartDelay)
			if restartDelay then
				dismissedTarget = nil
				local entry = if hovered then entries[hovered] else nil
				if entry then
					entry.press()
				else
					hideText()
				end
			else
				if hovered and clock.now() >= badgeUntil then
					dismissedTarget = hovered
				end

				hideText()
			end
		end,

		clear = clear,

		setStyle = function(id)
			Gui.paint(body, "BackgroundColor3", Gui.tint("panel", Gui.colors.panel))
			Gui.paint(caret, "BackgroundColor3", Gui.tint("panel", Gui.colors.panel))
			body:SetAttribute("PFXTooltipStyle", id)
		end,

		setFilter = function(value)
			filter = value
			clear()
		end,

		gestureSource = function(source)
			mouseSource = source
			refreshContent()
		end,

		setEnabled = function(value)
			enabled = value

			if not value then
				clear()
			end
		end,

		badge = function(target, value, duration)
			hideText()
			show(target, value, true)

			if not body.Visible then
				return
			end

			badgeUntil = clock.now() + (duration or Tokens.timing.wheelBadgeHide)
			local token = generation
			cancel = clock.after((duration or Tokens.timing.wheelBadgeHide), function()
				if generation == token then
					cancel = nil
					hideText()
				end
			end)
		end,

		register = function(target, fallback, owner, paintHover)
			target:SetAttribute("Hint", fallback)
			local old = entries[target]
			if old then
				return old
			end

			local lifetime = owner or scope
			local stroke: UIStroke? = nil

			if
				(target:IsA("GuiButton") or target:IsA("TextBox"))
				and target:GetAttribute("HintOnly") ~= true
				and target:GetAttribute("PFXOwnHoverStroke") ~= true
			then
				local visualName = target:GetAttribute("PFXHoverVisual")
				local visual = if type(visualName) == "string" then target:FindFirstChild(visualName) else nil
				local border = Gui.stroke(
					if visual and visual:IsA("GuiObject") then visual else target,
					Gui.tint("border", Tokens.colors.hoverStroke)
				)
				border.Name = "HoverStroke"
				border.Enabled = false

				stroke = border
			end

			local entry: Entry = { enter = function() end, leave = function() end, press = function() end }
			entry.enter = function()
				if not allowed(target) or lifetime.destroyed then
					return
				end

				if hoveredStroke then
					hoveredStroke.Enabled = false
				end

				if hoveredPaint and hovered ~= target then
					hoveredPaint(false)
				end

				dismissedTarget = nil
				hovered = target
				hoveredStroke, hoveredPaint = stroke, paintHover

				if paintHover then
					paintHover(target.Active and target.Interactable)
				end

				watchHover(target, stroke)
				entry.press()
			end

			-- A stationary click hides the tooltip until the next fresh hover without clearing
			-- the hover outline, invoking the hover painter twice or interrupting a wheel badge.
			entry.press = function()
				if hovered ~= target or lifetime.destroyed or clock.now() < badgeUntil then
					return
				end

				hideText()

				if hovered ~= target or dismissedTarget == target then
					return
				end

				local token = generation
				local unavailable = not target.Active
					or not target.Interactable
					or target:GetAttribute("Disabled") == true

				local compactHint = target:GetAttribute("PFXCompactHint") == true
				local delay = Tokens.timing.tooltipDelay

				if not unavailable and not compactHint then
					local requested = target:GetAttribute("HintDelay")
					local zone = target:GetAttribute("PFXGestureZone")

					if target:GetAttribute("PFXShortcutHint") == true then
						delay += 1
					elseif zone == "Stop" or zone == "StopCapsule" then
						delay *= 4
					elseif zone == "NumberField" or zone == "NumberCaption" then
						delay *= 3
						local multiplier = target:GetAttribute("PFXCurveFieldHintMultiplier")
						if type(multiplier) == "number" and multiplier == multiplier and multiplier > 0 then
							delay *= math.min(multiplier, 10)
						end
					elseif target:GetAttribute("PFXLongHintDelay") == true then
						delay *= 3
					elseif type(requested) == "number" and requested == requested then
						delay = 2 * math.clamp(requested, 0, 5)
					end
				end

				cancel = clock.after(delay, function()
					if
						token == generation
						and hovered == target
						and dismissedTarget ~= target
						and not lifetime.destroyed
					then
						cancel = nil
						show(target, (target:GetAttribute("Hint") :: string?) or fallback)
					end
				end)
			end

			entry.leave = function()
				if dismissedTarget == target then
					dismissedTarget = nil
				end

				if paintHover then
					paintHover(false)
				end

				if stroke then
					stroke.Enabled = false
				end

				if hovered == target then
					unwatchHover()
					hovered = nil
					hoveredStroke, hoveredPaint = nil, nil

					if clock.now() >= badgeUntil then
						if content.scroll.ScrollingEnabled then
							cancelDelay()
							local token = generation
							cancel = clock.after(0.12, function()
								cancel = nil

								if generation == token and not hovered and not bodyHovered then
									hide()
								end
							end)
						else
							hide()
						end
					end
				end
			end

			entries[target] = entry
			lifetime:track(target.MouseEnter:Connect(entry.enter))
			lifetime:track(target.MouseLeave:Connect(entry.leave))

			lifetime:track(target.InputBegan:Connect(function(event)
				local kind = event.UserInputType
				if
					-- Any mouse button or touch press dismisses the hint (no gesture semantics).
					(kind == Enum.UserInputType.Touch or string.match(kind.Name, "^MouseButton%d$") ~= nil)
					and clock.now() >= badgeUntil
				then
					dismissedTarget = target
					hideText()
				end
			end))

			local function dispose()
				if hovered == target or current == target then
					clear()
				end

				entries[target] = nil

				if stroke then
					stroke:Destroy()
				end
			end

			lifetime:track(target.Destroying:Connect(dispose))
			lifetime:addCleanup(dispose)
			return entry
		end,
	}

	registry[host] = controller

	for _, item in host:GetDescendants() do
		if item:IsA("GuiObject") and item:GetAttribute("PFXAutoHint") == true then
			controller.register(
				item,
				(item:GetAttribute("Hint") :: string?) or item.Name,
				pendingAutoScopes[item],
				pendingAutoPaints[item]
			)
		end
	end

	local watched: { [ScrollingFrame]: { RBXScriptConnection } } = {}
	local function unwatch(object: Instance)
		if object:IsA("ScrollingFrame") then
			local links = watched[object]
			watched[object] = nil

			if links then
				for _, link in links do
					link:Disconnect()
				end
			end
		end
	end

	local function watch(object: Instance)
		if object:IsA("ScrollingFrame") and not object:IsDescendantOf(extent) and not watched[object] then
			watched[object] = {
				object:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
					if
						(hovered and hovered:IsDescendantOf(object))
						or (current and current:IsDescendantOf(object))
					then
						clear()
					end
				end),
				object.Destroying:Connect(function()
					unwatch(object)
				end),
			}
		end
	end

	for _, object in host:GetDescendants() do
		watch(object)
	end

	scope:track(host.DescendantAdded:Connect(watch))
	scope:track(host.DescendantRemoving:Connect(unwatch))

	scope:addCleanup(function()
		if reflow then
			pcall(task.cancel, reflow)
			reflow = nil
		end

		clear()
		table.clear(entries)

		for object in watched do
			unwatch(object)
		end

		if registry[host] == controller then
			registry[host] = nil
		end
	end)

	return controller
end

return Tooltip
