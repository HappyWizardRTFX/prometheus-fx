--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local PanelScale = require(script.Parent.PanelScale)
local Layout = require(script.Parent.ColorStopLayout)
local Scope = require(script.Parent.Scope)
local Tooltip = require(script.Parent.Tooltip)
local Types = require(script.Parent.Parent.Shared.Types)
local Strip = {}

local function fade(parent: GuiObject, left: boolean): Frame
	local frame = Gui.frame(parent, {
		Name = if left then "FadeLeft" else "FadeRight",
		Position = if left then UDim2.fromOffset(1, 2) else UDim2.new(1, -17, 0, 2),
		Size = UDim2.fromOffset(16, 19),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Interactable = false,
		ZIndex = 12,
		Visible = false,
	})
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = if left then 0 else 180
	gradient.Transparency = NumberSequence.new(0, 1)
	gradient.Parent = frame
	return frame
end

type Capsule = {
	body: Frame,
	clip: Frame,
	edge: UIStroke,
	row: Frame,
	leftFade: Frame,
	rightFade: Frame,
	thumb: Frame,
	dividers: { Frame },
	carets: { Frame },
	scroll: number,
	first: string?,
	group: Layout.Group?,
	markers: { TextButton }?,
}

local function addCapsule(root: Frame, scope: Scope.Scope): Capsule
	local body = Gui.frame(root, {
		Name = "StopCapsule",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Active = true,
		ZIndex = 5,
	})
	Gui.corner(body, 8)
	local edge = Gui.stroke(body, Gui.tint("border", Gui.colors.border), 1)
	edge.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	local clip = Gui.frame(body, {
		Name = "ClippedStops",
		Position = UDim2.fromOffset(0, 1),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = 7,
	})
	local row = Gui.frame(clip, {
		Name = "StopRow",
		BackgroundTransparency = 1,
		ZIndex = 7,
	})
	local thumb = Gui.frame(body, {
		Name = "ScrollThumb",
		BackgroundColor3 = Gui.tint("SubText", Gui.colors.muted),
		Interactable = false,
		Visible = false,
		ZIndex = 13,
	})
	Tooltip.gestures(body, "StopCapsule", "Color stops", scope)
	return {
		body = body,
		clip = clip,
		edge = edge,
		row = row,
		leftFade = fade(body, true),
		rightFade = fade(body, false),
		thumb = thumb,
		dividers = {},
		carets = {},
		scroll = 0,
	}
end

local function placeHere(view: Capsule)
	local group = assert(view.group, "Missing capsule geometry")
	local limit = math.max(0, group.content - group.width)
	local scroll = view.scroll
	view.row.Position = UDim2.fromOffset(-scroll, 0)
	view.leftFade.Visible, view.rightFade.Visible = scroll > 0, scroll < limit
	view.thumb.Visible = group.scroll
	if group.scroll then
		local track = math.max(1, group.width - 4)
		local width = math.min(track, math.max(8, track * group.width / group.content))
		view.thumb.Size = UDim2.fromOffset(width, 2)
		view.thumb.Position = UDim2.fromOffset(2 + (track - width) * scroll / limit, 20)
	end
	local markers = assert(view.markers, "Missing capsule markers")
	for _, member in group.items do
		local marker = markers[member.index]
		local half = marker.Size.X.Offset / 2
		local x = member.offset - scroll
		local shown = math.min(group.width, x + half) - math.max(0, x - half)
		marker.Interactable = shown >= 7
	end
end

local function label(group: Layout.Group): string
	local counts: { number } = {}
	local times: { number } = {}
	for _, member in group.items do
		local last = #times
		if times[last] == member.t then
			counts[last] += 1
		else
			table.insert(times, member.t)
			table.insert(counts, 1)
		end
	end
	if #times == 1 then
		return tostring(#group.items) .. " points at Time " .. Gui.number(times[1])
	end
	local parts: { string } = {}
	for i = 1, math.min(#times, 3) do
		table.insert(parts, tostring(counts[i]) .. " at " .. Gui.number(times[i]))
	end
	if #times > 3 then
		table.insert(parts, "…")
	end
	return tostring(#group.items) .. " points · " .. table.concat(parts, ", ")
end

function Strip.new(root: Frame, ramp: Frame, scope: Scope.Scope)
	local views: { Capsule } = {}
	local leaders: { Frame } = {}
	local markerLayers: { [TextButton]: number } = {}
	local ownership: { [Instance]: Capsule } = {}
	local pairs: { [string]: string }? = nil
	local membership: { [string]: string }? = nil
	local lastKeys: { Types.Key }? = nil
	local lastWidth, lastScale, lastSession = 0, 0, nil :: any
	local lastDetached = false
	local lastFrozen, lastActive = false, nil :: string?
	local groups: { Layout.Group } = {}
	local hold: Layout.Held? = nil
	local heldViews: { [string]: number } = {}

	local function holdStop(id: string?, session: any)
		hold = if id and session == lastSession then Layout.hold(groups, id) else nil
		table.clear(heldViews)
		if hold then
			for i, view in views do
				if view.group and view.first then
					heldViews[view.first] = i
				end
			end
		end
		return hold
	end
	local function render(
		keys: { Types.Key },
		markers: { TextButton },
		selected: { [string]: boolean },
		active: string?,
		frozen: boolean,
		session: any,
		widthOverride: number?
	)
		local width, scale = widthOverride or PanelScale.logicalSize(ramp).X, PanelScale.scaleOf(ramp)
		if session ~= lastSession then
			pairs, membership = nil, nil
		end
		if not frozen or session ~= lastSession then
			hold = nil
		end
		local detached = if hold then hold.detached else false
		local changed = keys ~= lastKeys
			or detached ~= lastDetached
			or width ~= lastWidth
			or scale ~= lastScale
			or frozen ~= lastFrozen
			or session ~= lastSession
		-- Only a stop pressed inside a capsule keeps the old grouping until it leaves.
		-- A free or detached stop regroups live so stops spread out instead of overlapping.
		local locked = frozen and hold ~= nil and not hold.detached
		if changed then
			lastDetached = detached
			local nextPairs, nextMembership
			groups, nextPairs, nextMembership =
				Layout.calculate(keys, width, scale, pairs, if locked then membership else nil, hold)
			if not locked then
				pairs, membership = nextPairs, nextMembership
			end
			lastKeys, lastWidth, lastScale, lastFrozen, lastSession = keys, width, scale, frozen, session
		end
		-- Wheel scrolling owns its own viewport update. A warm paint keeps that viewport.
		if changed or active ~= lastActive then
			local count, lines = 0, 0
			local used: { [number]: boolean }? = if hold then {} else nil
			for _, group in groups do
				if not group.capsule then
					if not changed then
						continue
					end
					local member = group.items[1]
					local marker = markers[member.index]
					marker.Parent = root
					marker.Interactable = true
					marker.Size = UDim2.fromOffset(20, 20)
					local x = group.left + 7
					if detached and hold and member.id == hold.id then
						local origin = PanelScale.logicalPosition(ramp, root).X
						local extent = math.max(1, PanelScale.logicalSize(root).X)
						-- UDim offsets are integers. Project through the full strip to preserve subpixels.
						marker.Position = UDim2.fromScale((origin + member.x) / extent, 0)
					else
						marker.Position = UDim2.new(member.t, 10 - 20 * member.t + x - member.x, 0, 0)
					end
					if math.abs(x - member.x) > 1e-6 then
						lines += 1
						local line = leaders[lines]
						if not line then
							line = Gui.frame(root, {
								Name = "DisplacedStopLeader",
								AnchorPoint = Vector2.new(0.5, 0.5),
								BackgroundColor3 = Gui.tint("text", Gui.colors.text),
								BackgroundTransparency = 0.3,
								Interactable = false,
								ZIndex = 7,
							})
							leaders[lines] = line
						end
						local dx = x - member.x
						line.Rotation = math.deg(math.atan2(1, dx))
						line.Position = UDim2.fromOffset(10 + (member.x + x) / 2, -0.5)
						line.Size = UDim2.fromOffset(math.sqrt(dx * dx + 1), 1)
						line.Visible = true
					end
				else
					count += 1
					local id = group.items[1].id
					local first = if hold and membership then membership[id] or id else id
					local slot = if hold then heldViews[first] or count else count
					if used then
						used[slot] = true
					end
					if not views[slot] then
						local created = addCapsule(root, scope)
						views[slot] = created
						ownership[created.body], ownership[created.clip] = created, created
					end
					local view = views[slot]
					local newGroup = view.first ~= first or view.group == nil
					if newGroup then
						view.scroll = 0
					end
					if changed then
						view.group, view.first, view.markers = group, first, markers
						view.body.Visible = true
						view.body.Position = UDim2.fromOffset(10 + group.left, -1)
						view.body.Size = UDim2.fromOffset(group.width, 23)
						view.row.Size = UDim2.fromOffset(group.content, 20)
						view.body:SetAttribute("Hint", label(group))
						view.body:SetAttribute("PFXWheelOwner", if group.scroll then "StopCapsule" else nil)
					end
					for _, member in group.items do
						if changed then
							local marker = markers[member.index]
							marker.Parent = view.row
							marker.Size = UDim2.fromOffset(math.min(14, group.pitch), 20)
							marker.Position = UDim2.fromOffset(member.offset, 0)
						end
						if member.id == active then
							if member.offset - 7 < view.scroll then
								view.scroll = member.offset - 7
							elseif member.offset + 7 > view.scroll + group.width then
								view.scroll = member.offset + 7 - group.width
							end
						end
					end
					view.scroll = math.clamp(view.scroll, 0, math.max(0, group.content - group.width))
					placeHere(view)
					if changed then
						for i, x in group.dividers do
							local divider = view.dividers[i]
							if not divider then
								divider = Gui.frame(view.row, {
									Name = "StopDivider",
									Size = UDim2.fromOffset(1, 14),
									BackgroundColor3 = Gui.tint("SubText", Gui.colors.muted),
									BackgroundTransparency = 0.2,
									Interactable = false,
									ZIndex = 7,
								})
								view.dividers[i] = divider
							end
							divider.Position = UDim2.fromOffset(x - 0.5, 3)
							divider.Visible = true
						end
						for i = #group.dividers + 1, #view.dividers do
							view.dividers[i].Visible = false
						end
						local inset = math.min(13, group.width / 2)
						for i, caret in group.carets do
							if not view.carets[i] then
								local face = Gui.frame(view.body, {
									Name = "StopCaret",
									Size = UDim2.fromOffset(14, 14),
									AnchorPoint = Vector2.new(0.5, 0),
									BackgroundTransparency = 1,
									Interactable = false,
									ZIndex = 7,
								})
								local body, rim = view.body, view.edge
								local fill = Icons.mount(face, "StopCaretFill", body.BackgroundColor3, 14)
								local edge = Icons.mount(face, "StopCaretEdge", rim.Color, 14)
								edge.ZIndex = 8
								scope:track(
									body:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
										Icons.color(fill, body.BackgroundColor3)
									end)
								)
								scope:track(rim:GetPropertyChangedSignal("Color"):Connect(function()
									Icons.color(edge, rim.Color)
								end))
								view.carets[i] = face
							end
							local face = view.carets[i]
							face.Position = UDim2.fromOffset(
								math.clamp(caret.x - group.left, inset, group.width - inset),
								-10
							)
							face.Visible = true
						end
						for i = #group.carets + 1, #view.carets do
							view.carets[i].Visible = false
						end
					end
				end
			end
			if changed then
				for i = if used then 1 else count + 1, #views do
					if not used or not used[i] then
						views[i].body.Visible = false
						views[i].group = nil
					end
				end
				for i = lines + 1, #leaders do
					leaders[i].Visible = false
				end
			end
		end
		for i, key in keys do
			local marker = markers[i]
			local z = if key.id == active then 11 elseif selected[key.id] then 10 else 9
			if markerLayers[marker] ~= z then
				marker.ZIndex = z
				local visual = marker:FindFirstChild("Visual") :: GuiObject
				visual.ZIndex = z
				markerLayers[marker] = z
			end
		end
		lastActive = active
	end
	local function scroll(surface: GuiObject, steps: number): boolean
		local node: Instance? = surface
		while node and node ~= root do
			local view = ownership[node]
			if view and view.group and view.group.scroll and view.body.Visible then
				view.scroll = math.clamp(view.scroll - 16 * steps, 0, view.group.content - view.group.width)
				placeHere(view)
				return true
			end
			node = node.Parent
		end
		return false
	end
	return { render = render, scroll = scroll, holdStop = holdStop }
end

return Strip
