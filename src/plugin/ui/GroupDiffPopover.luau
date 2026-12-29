--!strict
local TweenService = game:GetService("TweenService")
local Gui = require(script.Parent.Gui)
local PanelScale = require(script.Parent.PanelScale)
local Tooltip = require(script.Parent.Tooltip)
local Scope = require(script.Parent.Scope)
local Group = require(script.Parent.Parent.studio.GroupAuthoring)
local Differences = require(script.Parent.Parent.studio.GroupDifferences)

local Popover = {}
local margin, rowHeight, maxRows = 8, 26, 8
local modules = { "Curves", "Emitter", "Texture" }

export type Context = {
	module: string,
	tab: string,
	small: boolean,
	members: { Instance },
	roster: Group.Roster,
	reports: { [string]: Differences.Report },
	property: string,
}

export type Actions = {
	goTo: (string, Differences.Row?) -> (),
	match: (Differences.Row) -> boolean,
}

local function sameRows(a: Differences.Report, b: Differences.Report): boolean
	if a == b then
		return true
	end

	if a.count ~= b.count then
		return false
	end

	for i, row in a.rows do
		local nextRow = b.rows[i]
		if
			row.key ~= nextRow.key
			or row.starred ~= nextRow.starred
			or row.differing ~= nextRow.differing
			or (row.match ~= nil) ~= (nextRow.match ~= nil)
		then
			return false
		end

		if #row.others ~= #nextRow.others then
			return false
		end

		for j, other in row.others do
			if other ~= nextRow.others[j] then
				return false
			end
		end
	end

	return true
end

local function sameContext(a: Context, b: Context): boolean
	if
		a.members ~= b.members
		or a.roster.primary ~= b.roster.primary
		or a.roster.nativeCount ~= b.roster.nativeCount
	then
		return false
	end

	if
		a.module ~= b.module
		or a.tab ~= b.tab
		or a.small ~= b.small
		or #a.roster.skipped ~= #b.roster.skipped
	then
		return false
	end

	for i, skipped in a.roster.skipped do
		local other = b.roster.skipped[i]
		if skipped.emitter ~= other.emitter or skipped.blocked ~= other.blocked then
			return false
		end
	end

	for _, module in modules do
		if not sameRows(a.reports[module], b.reports[module]) then
			return false
		end
	end

	return true
end

local function contains(object: GuiObject, pixel: Vector2): boolean
	local point = PanelScale.toLocal(pixel, object)
	local size = PanelScale.logicalSize(object)
	return point.X >= 0 and point.Y >= 0 and point.X < size.X and point.Y < size.Y
end

function Popover.new(host: GuiObject, anchor: GuiObject, scope: Scope.Scope, actions: Actions)
	local context: Context? = nil
	local root: Frame? = nil
	local contents: Scope.Scope? = nil
	local matching = false
	local layoutBody: ((number, number) -> ())? = nil
	local naturalHeight = 0

	local function close(): boolean
		local active = contents
		if not active then
			return false
		end

		contents, root, layoutBody = nil, nil, nil
		active:destroy()
		return true
	end

	scope:addCleanup(close)

	local function layout()
		local frame = root
		if not frame or not layoutBody then
			return
		end

		local size = PanelScale.logicalSize(host)
		local at = PanelScale.logicalPosition(anchor, host)
		local buttonSize = PanelScale.logicalSize(anchor, host)

		local width, height =
			math.min(300, math.max(0, size.X - 2 * margin)),
			math.min(naturalHeight, math.max(0, size.Y - 2 * margin))
		local x = math.clamp(at.X + buttonSize.X - width, margin, math.max(margin, size.X - margin - width))
		local y = at.Y + buttonSize.Y + margin
		if y + height > size.Y - margin then
			y = at.Y - margin - height
		end

		y = math.clamp(y, margin, math.max(margin, size.Y - margin - height))
		frame.Size, frame.Position = UDim2.fromOffset(width, height), UDim2.fromOffset(x, y)
		layoutBody(width, height)
	end

	local function goTo(module: string, row: Differences.Row?)
		close()
		actions.goTo(module, row)
	end

	local function match(row: Differences.Row): boolean
		matching = true
		local ok, result = pcall(actions.match, row)
		matching = false

		if not ok then
			error(result, 0)
		end

		return result
	end

	local function rebuild(state: Context)
		close()
		local report = state.reports[state.module]
		if report.count == 0 then
			return
		end

		local owned = Scope.new()
		local frame = Gui.frame(host, {
			Name = "GroupDiffPopover",
			ZIndex = 79,
			ClipsDescendants = true,
			Active = true,
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		})
		owned:own(frame)

		contents, root = owned, frame
		Gui.corner(frame, 8)
		Gui.stroke(frame, Gui.tint("divider", Gui.colors.border))

		Gui.label(frame, {
			Name = "Header",
			Text = (if report.count == 1 then "%d setting differs in %s" else "%d settings differ in %s"):format(
				report.count,
				state.module
			),
			TextSize = 12,
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.new(1, -16, 0, 22),
			ZIndex = 80,
		})

		local rows = Gui.scroller(frame, {
			Name = "Rows",
			Position = UDim2.fromOffset(0, 22),
			CanvasSize = UDim2.fromOffset(0, report.count * rowHeight),
			ScrollBarThickness = 4,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollingEnabled = report.count > maxRows,
			ZIndex = 80,
		})

		local labels = {}

		for i, row in report.rows do
			local button = Gui.button(rows, "", {
				Name = "Difference",
				Position = UDim2.fromOffset(4, (i - 1) * rowHeight),
				Size = UDim2.new(1, -8, 0, rowHeight),
				BackgroundTransparency = 0.18,
				ZIndex = 80,
			})
			button:SetAttribute("DifferenceKey", row.key)

			Tooltip.attach(
				button,
				"Go to " .. row.label .. " — Jump right to this setting so you can compare or change it.",
				owned
			)

			local key = Gui.label(button, {
				Name = "Key",
				Text = row.label,
				TextSize = 11,
				ZIndex = 81,
				Position = UDim2.fromOffset(4, 0),
			})

			local value = Gui.label(button, {
				Name = "Values",
				Text = "★ " .. row.starred .. " · " .. table.concat(row.others, ", "),
				TextSize = 11,
				TextColor3 = Gui.colors.muted,
				ZIndex = 81,
			})
			labels[i] = { key = key, value = value, canMatch = row.match ~= nil }

			owned:track(button.Activated:Connect(function()
				goTo(state.module, row)
			end))

			if row.match then
				local use = Gui.button(button, "", {
					Name = "MatchStarred",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -4, 0, 3),
					Size = UDim2.fromOffset(56, 20),
					ZIndex = 82,
				})

				Gui.label(use, {
					Name = "Caption",
					Text = "Match ★",
					TextSize = 10,
					Font = Enum.Font.GothamMedium,
					TextXAlignment = Enum.TextXAlignment.Center,
					Size = UDim2.fromScale(1, 1),
					Interactable = false,
					ZIndex = 83,
				})

				owned:track(use.Activated:Connect(function()
					match(row)
				end))

				Tooltip.attach(
					use,
					"Match ★ — Copy the starred emitter's " .. row.label .. " to all selected emitters.",
					owned
				)
			end
		end

		local footer = Gui.frame(frame, { Name = "Footer", BackgroundTransparency = 1, ZIndex = 80 })
		local divider = Gui.frame(footer, {
			Size = UDim2.new(1, -16, 0, 1),
			Position = UDim2.fromOffset(8, 0),
			BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
		})
		divider.ZIndex = 80

		local footerHeight = 1
		local function footerLine(text: string, linked: string?)
			local properties = {
				Position = UDim2.fromOffset(8, footerHeight),
				Size = UDim2.new(1, -16, 0, 18),
				BackgroundTransparency = 1,
				TextColor3 = Gui.colors.muted,
				TextSize = 11,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 80,
			}

			if linked then
				local link = Gui.button(footer, text, properties)
				link.Name = "Elsewhere" .. linked
				owned:track(link.Activated:Connect(function()
					goTo(linked, nil)
				end))
			else
				local label = Gui.label(footer, properties)
				label.Text = text
			end

			footerHeight += 18
		end

		for _, module in modules do
			local count = state.reports[module].count
			if module ~= state.module and count > 0 then
				footerLine(("Elsewhere: %s ≠ %d"):format(module, count), module)
			end
		end

		footerLine(("Any edit sets the value on all %d."):format(#state.roster.eligible))

		if #state.roster.skipped > 0 then
			local reasons = {}

			for _, member in state.roster.skipped do
				local reason = member.blocked or "unavailable"
				if not table.find(reasons, reason) then
					table.insert(reasons, reason)
				end
			end

			footerLine(("%d skipped: %s"):format(#state.roster.skipped, table.concat(reasons, ", ")))
		end

		if state.module == "Curves" and state.roster.nativeCount > 0 then
			footerLine(
				("Editing saves %d native %s curves in PFX format."):format(
					state.roster.nativeCount,
					state.property
				)
			)
		end

		local height = math.min(report.count, maxRows) * rowHeight
		naturalHeight = 22 + height + footerHeight

		layoutBody = function(width, available)
			local scrollHeight = math.max(0, math.min(height, available - 22 - footerHeight))
			rows.Size = UDim2.new(1, 0, 0, scrollHeight)
			rows.ScrollingEnabled = report.count * rowHeight > scrollHeight

			footer.Position, footer.Size =
				UDim2.fromOffset(0, 22 + scrollHeight), UDim2.new(1, 0, 0, footerHeight)

			for _, label in labels do
				local right = if label.canMatch then 60 else 4
				local keyWidth = math.min(112, math.floor(width * 0.36), math.max(0, width - right - 16))
				label.key.Size = UDim2.fromOffset(keyWidth, rowHeight)
				label.value.Position = UDim2.fromOffset(8 + keyWidth, 0)
				label.value.Size = UDim2.new(1, -(8 + keyWidth + right), 0, rowHeight)
			end
		end

		layout()
	end

	scope:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	scope:track(anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(layout))
	scope:track(anchor:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))

	return {
		update = function(nextContext: Context)
			local previous = context
			context = nextContext

			if not root or not previous then
				return
			end

			if not sameContext(previous, nextContext) then
				if matching then
					rebuild(nextContext)
				else
					close()
				end
			else
				layout()
			end
		end,

		toggle = function(): boolean
			if close() then
				return true
			end

			if context and context.reports[context.module].count > 0 then
				rebuild(context)
				return true
			end

			return false
		end,

		close = close,

		frame = function(): Frame?
			return root
		end,

		goTo = goTo,
		match = match,

		outside = function(pixel: Vector2)
			local frame = root
			if frame and not contains(frame, pixel) and not contains(anchor, pixel) then
				close()
			end
		end,
	}
end

function Popover.reveal(target: GuiObject)
	local ancestor: Instance? = target.Parent
	while ancestor and not ancestor:IsA("ScrollingFrame") do
		ancestor = ancestor.Parent
	end

	if ancestor and ancestor:IsA("ScrollingFrame") then
		local scroll = ancestor
		local at = PanelScale.logicalPosition(target, scroll)
		local size = PanelScale.logicalSize(target, scroll)
		local viewport = PanelScale.viewportSize(scroll)
		local offset = PanelScale.canvasPosition(scroll)

		local delta = if at.Y < margin
			then at.Y - margin
			else math.max(0, at.Y + size.Y + margin - viewport.Y)
		PanelScale.setCanvasPosition(scroll, Vector2.new(offset.X, math.max(0, offset.Y + delta)))
	end

	local existing = target:FindFirstChild("GroupFlash")
	if existing then
		existing:Destroy()
	end

	local stroke = Gui.stroke(target, Gui.tint("accent", Gui.colors.accent), 2)
	stroke.Name = "GroupFlash"
	local tween = TweenService:Create(stroke, TweenInfo.new(0.6), { Transparency = 1 })
	tween.Completed:Once(function()
		stroke:Destroy()
		tween:Destroy()
	end)

	tween:Play()
end

return Popover
