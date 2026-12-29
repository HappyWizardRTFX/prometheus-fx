--!strict
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local Tokens = require(script.Parent.ThemeTokens)
local Palette = require(script.Parent.StudioPalette)
local AccentPalette = require(script.Parent.AccentPalette)
local LightPalette = require(script.Parent.LightPalette)

local Ink = {}

type ColorState = { base: Color3, applied: Color3? }

type Node = {
	links: { [string]: RBXScriptConnection },
	kind: string?,
	backdrop: boolean?,
	colors: { [string]: ColorState },
	opacity: number?,
	appliedOpacity: number?,
}

local roles: { [string]: string } = {
	[Tokens.dark.text:ToHex()] = "MainText",
	[Tokens.dark.muted:ToHex()] = "SubText",
	[Tokens.dark.dim:ToHex()] = "SubText",
	[Tokens.dark.groupSecondary:ToHex()] = "SubText",
	[Tokens.dark.groupCaption:ToHex()] = "SubText",
	[Tokens.dark.accent:ToHex()] = "accent",
	[Tokens.dark.onAccent:ToHex()] = "onAccent",
	[Tokens.dark.curve:ToHex()] = "curve",
	[Tokens.dark.point:ToHex()] = "key",
}

type Layer = (Color3) -> Color3

local function category(o: Instance): string?
	if o:IsA("TextLabel") and o:GetAttribute("PFXGraphSampleDigit") == true then
		-- The graph owns the value color and the explicitly requested digit opacity.
		return nil
	end

	if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
		if o.Text ~= "" then
			return "TextColor3"
		end

		if o:IsA("TextBox") and o.PlaceholderText ~= "" then
			return "PlaceholderColor3"
		end
	elseif o:IsA("ImageLabel") and o.Parent and o.Parent:GetAttribute("PFXIconKind") then
		return "ImageColor3"
	end

	return nil
end

local function backdrop(
	o: GuiObject,
	behind: Color3,
	outer: Layer?,
	fixed: boolean
): (Color3, Layer?, boolean)
	local canvas = if o.BackgroundTransparency == 1
		then behind
		elseif o.BackgroundTransparency == 0 then o.BackgroundColor3
		else Tint.composite(o.BackgroundColor3, behind, o.BackgroundTransparency)

	local layer = outer

	if o:IsA("CanvasGroup") and (o.GroupTransparency ~= 0 or o.GroupColor3 ~= Tokens.dark.white) then
		local alpha, shade = o.GroupTransparency, o.GroupColor3

		layer = function(c)
			local mixed =
				Tint.composite(Color3.new(c.R * shade.R, c.G * shade.G, c.B * shade.B), behind, alpha)

			return if outer then outer(mixed) else mixed
		end
	end

	return canvas, layer, fixed or o:GetAttribute("PFXFixedPalette") == true
end

local function accessible(
	base: Color3,
	alpha: number,
	canvas: Color3,
	minimum: number,
	group: ((Color3) -> Color3)?
): (Color3, number)
	local background = if group then group(canvas) else canvas
	local function ratio(color: Color3, transparency: number)
		local ink = Tint.composite(color, canvas, transparency)
		return Tint.contrast(if group then group(ink) else ink, background)
	end

	if ratio(base, alpha) >= minimum then
		return base, alpha
	end

	local black, white = Tokens.dark.black, Tokens.dark.white
	local endpoint = if ratio(white, alpha) >= ratio(black, alpha) then white else black
	local safe = minimum + 0.055
	if ratio(endpoint, alpha) < safe then
		endpoint = if ratio(white, 0) >= ratio(black, 0) then white else black
		local low, high = 0, alpha

		for _ = 1, 10 do
			local mid = (low + high) / 2
			if ratio(endpoint, mid) >= safe then
				low = mid
			else
				high = mid
			end
		end

		alpha = low
	end

	local low, high = 0, 1

	for _ = 1, 10 do
		local mid = (low + high) / 2
		if ratio(base:Lerp(endpoint, mid), alpha) >= safe then
			high = mid
		else
			low = mid
		end
	end

	return base:Lerp(endpoint, high), alpha
end

function Ink.new(root: Instance, textChanged: (() -> ())?)
	local accentId: AccentPalette.Id = "Mint"
	local accentCustom = AccentPalette.custom(nil)
	local colors: Palette.Colors? = nil
	local lightStep: LightPalette.Step? = nil
	local entries: { [Instance]: Node } = {}
	local full, queued, closed, running = true, false, false, false
	local pending: { [Instance]: boolean } = {}
	local changedText = false
	local contrastCache: { [string]: { color: Color3, opacity: number } } = {}
	local flush: () -> ()
	local function invalidate(o: Instance?)
		if closed or running then
			return
		end

		if o then
			pending[o] = true
		else
			full = true
		end

		if queued then
			return
		end

		queued = true
		task.defer(function()
			queued = false
			flush()
		end)
	end

	local function track(o: GuiObject, background: boolean): Node
		local row = entries[o]
		if not row then
			row = { links = {}, colors = {}, kind = category(o) }
			entries[o] = row
		elseif
			row.links.Visible
			and (not background or row.backdrop)
			and (not row.kind or row.links[row.kind])
		then
			return row
		end

		local function listen(prop: string, callback: () -> ())
			if not row.links[prop] then
				row.links[prop] = o:GetPropertyChangedSignal(prop):Connect(callback)
			end
		end

		local function redraw()
			invalidate(o)
		end

		if not row.links.Visible then
			listen("Visible", redraw)

			if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
				local function contentChanged()
					local kind = category(o)
					if row.kind ~= kind then
						row.kind = kind
						redraw()
					end
				end

				listen("Text", contentChanged)

				if o:IsA("TextBox") then
					listen("PlaceholderText", contentChanged)
				end
			end
		end

		if background and not row.backdrop then
			row.backdrop = true
			listen("BackgroundColor3", redraw)
			listen("BackgroundTransparency", redraw)

			if o:IsA("CanvasGroup") then
				listen("GroupColor3", redraw)
				listen("GroupTransparency", redraw)
			end
		end

		local kind = row.kind
		if kind and not row.links[kind] then
			listen(kind, function()
				local previous = row.colors[kind]
				if not previous or (o :: any)[kind] ~= previous.applied then
					redraw()
				end
			end)

			local opacity = if kind == "ImageColor3" then "ImageTransparency" else "TextTransparency"
			listen(opacity, function()
				if (o :: any)[opacity] ~= row.appliedOpacity then
					redraw()
				end
			end)

			if not row.links.ParentPath then
				row.links.ParentPath = o.AncestryChanged:Connect(redraw)
			end
		end

		return row
	end

	local function paint(
		o: GuiObject,
		row: Node,
		p: string,
		t: string,
		canvas: Color3,
		group: ((Color3) -> Color3)?,
		fixed: boolean
	)
		local target: any = o
		local color, transparency = target[p], target[t]
		local state = row.colors[p]
		if not state or color ~= state.applied then
			local nextState: ColorState = { base = color }
			row.colors[p] = nextState
			state = nextState
		end

		if row.opacity == nil or transparency ~= row.appliedOpacity then
			row.opacity = transparency
		end

		local base = state.base

		if colors and not fixed then
			local role = roles[base:ToHex()]

			if
				colors.onAccent
				and base == Tokens.dark.background
				and colors.accent
				and canvas == AccentPalette.rehue(colors.accent, accentId, accentCustom)
			then
				role = "onAccent"
			end

			if role == "MainText" and o:IsA("TextButton") then
				role = "ButtonText"
			end

			if lightStep and role ~= "onAccent" then
				base = LightPalette.ink(state.base, p, lightStep)
			elseif role then
				base = colors[role] or base
			end
		end

		if not fixed and AccentPalette.isFamily(state.base) then
			base = AccentPalette.rehue(base, accentId, accentCustom)
		end

		-- The approved disabled state has45% ink. Contrast correction must not
		-- turn that explicit unavailable state back into an enabled-looking one.
		local desired, opacity

		if o:GetAttribute("PFXDisabledInk") == true then
			desired, opacity = base, 0.55
		else
			local minimum, alpha = if p == "ImageColor3" then 3 else 4.5, row.opacity or 0

			-- A leaf without a CanvasGroup depends only on these resolved inputs.
			-- Dark rows share them just as Light and Studio rows do.
			if not group then
				local key = string.pack(
					"dddddddd",
					base.R,
					base.G,
					base.B,
					canvas.R,
					canvas.G,
					canvas.B,
					minimum,
					alpha
				)
				local cached = contrastCache[key]

				if cached then
					desired, opacity = cached.color, cached.opacity
				else
					desired, opacity = accessible(base, alpha, canvas, minimum)
					contrastCache[key] = { color = desired, opacity = opacity }
				end
			else
				desired, opacity = accessible(base, alpha, canvas, minimum, group)
			end
		end

		if color ~= desired then
			target[p] = desired

			if p ~= "ImageColor3" then
				changedText = true
			end
		end

		if transparency ~= opacity then
			target[t] = opacity

			if p ~= "ImageColor3" then
				changedText = true
			end
		end

		state.applied, row.appliedOpacity = target[p], target[t]
	end

	local function visit(o: Instance, canvas: Color3, group: Layer?, fixed: boolean): boolean
		local textOrImage = o:IsA("TextLabel")
			or o:IsA("TextButton")
			or o:IsA("TextBox")
			or (o:IsA("ImageLabel") and o.Parent ~= nil and o.Parent:GetAttribute("PFXIconKind") ~= nil)
		local kind = if textOrImage then category(o) else nil

		if o:IsA("GuiObject") then
			if not o.Visible then
				if textOrImage or #o:GetChildren() > 0 then
					track(o, false)
				end

				return false
			end

			canvas, group, fixed = backdrop(o, canvas, group, fixed)

			if textOrImage then
				local row = track(o, kind ~= nil)

				if kind then
					paint(
						o,
						row,
						kind,
						if kind == "ImageColor3" then "ImageTransparency" else "TextTransparency",
						canvas,
						group,
						fixed
					)
				end
			end
		end

		local relevant = kind ~= nil

		for _, child in o:GetChildren() do
			if (child:IsA("GuiObject") or child:IsA("Folder")) and visit(child, canvas, group, fixed) then
				relevant = true
			end
		end

		if relevant and o:IsA("GuiObject") then
			track(o, true)
		end

		return relevant
	end

	local function repaintBranch(node: Instance, work: { [Instance]: boolean })
		if node == root then
			visit(root, Tokens.dark.black, nil, false)
			return
		end

		local path = {}
		local parent = node.Parent
		while parent do
			if work[parent] then
				return
			end

			table.insert(path, parent)

			if parent == root then
				break
			end

			parent = parent.Parent
		end

		if parent ~= root then
			return
		end

		local canvas, group, fixed = Tokens.dark.black, nil :: Layer?, false

		for i = #path, 1, -1 do
			local ancestor = path[i]
			if ancestor:IsA("GuiObject") then
				track(ancestor, true)

				if not ancestor.Visible then
					return
				end

				canvas, group, fixed = backdrop(ancestor, canvas, group, fixed)
			end
		end

		visit(node, canvas, group, fixed)
	end

	flush = function()
		if closed or running or (not full and not next(pending)) then
			return
		end

		running = true
		changedText = false
		local work = pending

		pending = {}

		if full then
			full = false
			visit(root, Tokens.dark.black, nil, false)
		else
			for o in work do
				repaintBranch(o, work)
			end
		end

		table.clear(contrastCache)
		running = false

		if changedText and textChanged then
			textChanged()
		end
	end

	local added = root.DescendantAdded:Connect(function(o)
		if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
			if category(o) then
				invalidate(o)
			else
				track(o, false)
			end
		elseif o:IsA("ImageLabel") and category(o) then
			invalidate(o)
		end
	end)

	local function remove(o: Instance)
		local row = entries[o]
		if row then
			for _, link in row.links do
				link:Disconnect()
			end
		end

		entries[o], pending[o] = nil, nil
	end

	local removed = root.DescendantRemoving:Connect(remove)

	return {
		flush = flush,
		invalidate = invalidate,

		ownsInk = function(o: Instance, property: string, base: Color3, current: Color3): boolean
			local row = entries[o]
			local ink = if row and row.kind == property then row.colors[property] else nil
			return ink ~= nil and ink.base == base and ink.applied == current
		end,

		setAccent = function(value: string, custom: any?)
			accentId = AccentPalette.normalize(value)
			accentCustom = AccentPalette.custom(custom)
			invalidate(nil)
		end,

		update = function(nextColors: Palette.Colors?, step: LightPalette.Step?)
			colors, lightStep = nextColors, step
			invalidate(nil)
		end,

		close = function()
			closed = true
			added:Disconnect()
			removed:Disconnect()

			for o in entries do
				remove(o)
			end

			table.clear(pending)
		end,
	}
end

return Ink
