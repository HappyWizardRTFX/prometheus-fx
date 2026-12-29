--!strict
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Scope = require(script.Parent.Scope)
local PanelScale = require(script.Parent.PanelScale)
local Input = require(script.Parent.InputAdapter)
local Types = require(script.Parent.WheelTypes)
local Tokens = require(script.Parent.DesignTokens)
local Gui = require(script.Parent.Gui)
local Tooltip = require(script.Parent.Tooltip)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Body = require(script.Parent.BodyScroll)

local Wheel = {}

type Clock = { now: () -> number, after: (number, () -> ()) -> () -> () }

local default: Clock = {
	now = os.clock,

	after = function(seconds, work)
		local thread = task.delay(seconds, work)
		return function()
			pcall(task.cancel, thread)
		end
	end,
}

local function visible(target: GuiObject): boolean
	local node: Instance? = target
	while node and node:IsA("GuiObject") do
		if not node.Visible then
			return false
		end

		node = node.Parent
	end

	return node ~= nil and target.Parent ~= nil
end

function Wheel.new(
	input: Input.Input,
	scope: Scope.Scope,
	hints: Tooltip.Controller,
	clockPort: Clock?
): Types.Controller
	local clock = clockPort or default
	local entries: { [GuiObject]: any } = {}
	local delivered = setmetatable({} :: { [InputObject]: boolean }, { __mode = "k" })
	local group: any = nil
	local hover: any = nil
	local registered = 0
	local order = 0

	local function paintOutline(entry: any)
		if entry.stroke then
			local focus = entry.focusTarget :: TextBox?
			entry.stroke.Enabled = (hover ~= nil and hover.entry == entry and hover.armed)
				or (focus ~= nil and focus:IsFocused())
		end
	end

	local function arm(h: any)
		if h.armed then
			return
		end

		h.armed = true
		paintOutline(h.entry)

		for _, lease in h.scrolls do
			if Body.hold(lease.object, h.target, true) then
				lease.managed = true
			else
				lease.before = lease.object.ScrollingEnabled
				lease.owned = true
				lease.object.ScrollingEnabled = false
			end
		end
	end

	local function stopHover()
		local h = hover
		hover = nil

		if not h then
			return
		end

		for _, lease in h.scrolls do
			if lease.managed then
				Body.hold(lease.object, h.target, false)
			elseif lease.owned and lease.object.Parent and lease.object.ScrollingEnabled == false then
				lease.object.ScrollingEnabled = lease.before
			end
		end

		paintOutline(h.entry)
	end

	local function finish(cancel: boolean)
		if group then
			input:finish(cancel)
		end
	end

	local function badge(g: any, refresh: boolean?)
		if g.entry.spec.showBadge == false then
			return
		end

		local actual = g.entry.spec.read()
		if actual == nil then
			return
		end

		local text = if g.entry.spec.format then g.entry.spec.format(actual) else Format.display(actual)
		if refresh or text ~= g.badge then
			g.badge = text
			hints.badge(g.target, text)
		end
	end

	local function valid(g: any): boolean
		return visible(g.target)
			and input.widget.Enabled
			and not input:modalBlocked(g.target)
			and (not g.entry.spec.valid or g.entry.spec.valid())
	end

	local function tick()
		if hover then
			local h = hover
			if
				not visible(h.target)
				or h.target:GetAttribute("PFXDisabledInk") == true
				or not input.widget.Enabled
				or input:modalBlocked(h.target)
				or not input:inside(h.target)
			then
				stopHover()
			end
		end

		local g = group
		if not g then
			return
		end

		if not valid(g) then
			finish(true)
			stopHover()
			return
		end

		if not g.entry.spec.pending or not g.entry.spec.pending() then
			local actual = g.entry.spec.read()
			if actual ~= nil and actual ~= g.desired then
				g.base, g.sum, g.correction, g.desired = actual, 0, 0, actual
			end
		end

		badge(g)
	end

	local function attach(targets: { GuiObject }, spec: Types.Spec, owner: Scope.Scope): Types.Entry
		local target = assert(targets[1], "Wheel needs a target")
		local stroke: UIStroke? = nil

		if spec.showHoverStroke ~= false and target:GetAttribute("PFXOwnHoverStroke") ~= true then
			local outline = Gui.stroke(
				spec.visual or target,
				spec.hoverColor or Gui.tint("selectedStroke", Gui.colors.accent)
			)
			outline.Name = "WheelStroke"
			outline.Enabled = false

			owner:own(outline)
			stroke = outline
		end

		order += 1

		local focus = spec.focusTarget
			or (if spec.showFocusStroke and target:IsA("TextBox") then target else nil)

		local entry: any =
			{ target = target, spec = spec, stroke = stroke, focusTarget = focus, order = order }

		if stroke and focus then
			stroke.LineJoinMode = Enum.LineJoinMode.Round
			owner:track(focus.Focused:Connect(function()
				paintOutline(entry)
			end))

			owner:track(focus.FocusLost:Connect(function()
				paintOutline(entry)
			end))
		end

		registered += 1

		local function enter(surface: GuiObject?)
			local object = surface or target
			if
				not visible(object)
				or object:GetAttribute("PFXDisabledInk") == true
				or not input.widget.Enabled
				or input:modalBlocked(object)
				or owner.destroyed
			then
				return
			end

			if hover and hover.entry == entry and hover.target == object then
				return
			end

			if group and group.entry ~= entry then
				finish(false)
			end

			stopHover()
			local scrolls = {}
			local node = object.Parent
			while node do
				if node:IsA("ScrollingFrame") then
					local lease: any = { object = node, before = node.ScrollingEnabled, owned = false }
					table.insert(scrolls, lease)
				end

				node = node.Parent
			end

			hover = {
				entry = entry,
				target = object,
				scrolls = scrolls,
				armed = false,
			}
			arm(hover)
		end

		local function leave()
			if group and group.entry == entry then
				finish(false)
			end

			if hover and hover.entry == entry then
				stopHover()
			end
		end

		entry.enter, entry.leave = enter, leave

		for _, object in targets do
			entries[object] = entry
			owner:track(object.MouseEnter:Connect(function()
				enter(object)
			end))

			owner:track(object.MouseLeave:Connect(leave))
		end

		owner:addCleanup(function()
			leave()
			registered -= 1

			for _, object in targets do
				if entries[object] == entry then
					entries[object] = nil
				end
			end
		end)

		return entry
	end

	local function owns(surface: GuiObject): boolean
		local cursor: Instance? = surface
		while cursor and cursor:IsA("GuiObject") do
			if entries[cursor] then
				return true
			end

			cursor = cursor.Parent
		end

		return false
	end

	local function route(event: InputObject, surface: GuiObject): boolean
		if
			event.UserInputType ~= Enum.UserInputType.MouseWheel
			or not input.widget.Enabled
			or scope.destroyed
		then
			return false
		end

		if delivered[event] then
			return true
		end

		local object: Instance? = surface
		local entry: any = nil

		while object and object:IsA("GuiObject") do
			if entries[object] then
				entry = entries[object]
				break
			end

			object = object.Parent
		end

		if
			not entry
			or not visible(surface)
			or input:modalBlocked(surface)
			or (input.active and not group)
		then
			return false
		end

		local direction = math.sign(Input.wheelDelta(event))
		if direction == 0 then
			return false
		end

		if group and group.entry ~= entry then
			finish(false)
		end

		input:captureModifiers(event)

		if not hover or hover.entry ~= entry or hover.target ~= surface then
			entry.enter(surface)
		end

		tick()

		if not hover or not hover.armed then
			return false
		end

		if not group then
			if entry.spec.prepare and not entry.spec.prepare() then
				return false
			end

			-- Committing a focused draft may settle Input and release its hover
			-- lease. This same already-armed notch still owns all scroll ancestors.
			if not hover or hover.entry ~= entry then
				entry.enter(surface)

				if hover then
					arm(hover)
				end
			end

			if not visible(surface) or input:modalBlocked(surface) or not entry.spec.begin() then
				return false
			end

			local value = entry.spec.read()
			if value == nil then
				entry.spec.finish(true)
				return false
			end

			local g: any = {
				entry = entry,
				target = surface,
				base = value,
				sum = 0,
				correction = 0,
				desired = value,
				timeout = nil,
			}
			group = g

			input.active, input.activeSurface, input.state = true, surface, "Wheel"

			input.onFinish = function(cancel)
				if group ~= g then
					return
				end

				group = nil

				if g.timeout then
					g.timeout()
					g.timeout = nil
				end

				entry.spec.finish(cancel)
			end
		end

		local g = group
		if not valid(g) then
			finish(true)
			return false
		end

		local steps = entry.spec.steps()
		local mods = input.modifiers
		local step = if MouseGestures.held("small", input.mouseSettings, mods)
			then steps.ctrl
			else if MouseGestures.held("big", input.mouseSettings, mods) then steps.shift else steps.base
		local corrected = direction * step - g.correction
		local sum = g.sum + corrected
		g.correction = (sum - g.sum) - corrected
		g.sum = sum
		local desired = Arithmetic.cleanStep(g.base + sum, g.base, sum)
		local candidate = entry.spec.clamp(desired)

		if candidate ~= candidate or math.abs(candidate) == math.huge then
			finish(true)
			return false
		end

		if candidate ~= desired then
			g.base, g.sum, g.correction = candidate, 0, 0
		end

		if not entry.spec.change(candidate) then
			finish(true)
			return false
		end

		g.desired = candidate
		badge(g, true)
		delivered[event] = true

		task.defer(function()
			delivered[event] = nil
		end)

		if g.timeout then
			g.timeout()
		end

		g.timeout = clock.after(Tokens.timing.wheelCommitIdle, function()
			if group == g then
				g.timeout = nil
				finish(false)
			end
		end)

		return true
	end

	scope:addCleanup(function()
		finish(true)
		stopHover()
		table.clear(entries)
	end)

	return {
		at = function(parent, point)
			local best: GuiObject? = nil
			local bestOrder = 0

			local function contains(object: GuiObject): boolean
				local offset = point - PanelScale.logicalPosition(object, parent)
				local size = if object:IsA("ScrollingFrame")
					then PanelScale.viewportSize(object)
					else PanelScale.logicalSize(object, parent)

				return offset.X >= 0 and offset.X < size.X and offset.Y >= 0 and offset.Y < size.Y
			end

			for target, entry in entries do
				if
					target:IsDescendantOf(parent)
					and visible(target)
					and target:GetAttribute("PFXDisabledInk") ~= true
					and (not best or target.ZIndex > best.ZIndex or (target.ZIndex == best.ZIndex and entry.order > bestOrder))
					and contains(target)
				then
					local ancestor = target.Parent
					while ancestor and ancestor:IsA("GuiObject") do
						if ancestor.ClipsDescendants and not contains(ancestor) then
							break
						end

						if ancestor == parent then
							best, bestOrder = target, entry.order
							break
						end

						ancestor = ancestor.Parent
					end
				end
			end

			return best
		end,

		attach = attach,
		route = route,
		owns = owns,
		finish = finish,
		tick = tick,
		clearHover = stopHover,

		active = function()
			return group ~= nil
		end,

		count = function()
			return registered
		end,
	}
end

return Wheel
