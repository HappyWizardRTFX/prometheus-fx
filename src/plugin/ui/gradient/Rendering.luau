--!strict
-- Shows the gradient of the open emitter.
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Help = require(script.Parent.Parent.HelpContent)
local Context = require(script.Parent.Context)

local Rendering = {}

local function removeTint(color: Color3): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.max(v, 0.6))
end

-- The hint of the button that deletes saved colors.
local function describeTrash(editor: Context.Context, trash: GuiObject)
	Help.apply(trash, {
		title = "Saved colors",
		paragraphs = {},
		width = 260,
		rows = {
			{ combo = "Click", result = "Clear the selected saved color" },
			{ combo = "Drag a slot here", result = "Delete it" },
			{
				combo = Help.combo("clearColors", editor.input.mouseSettings),
				result = "Clear all saved colors",
			},
		},
	})
end

-- The time, the color and the buttons of the selected stop.
local function showSelectedStop(editor: Context.Context, s: any, k: any)
	local time = editor.time
	local swatch = editor.swatch
	local stopTitle = editor.stopTitle
	local selectedHint = editor.selectedHint
	local remove = editor.remove

	local selected = k ~= nil
	selectedHint.Visible = not selected
	selectedHint.Text = if s
		then "Click a point to edit it. "
			.. Help.combo("addStop", editor.input.mouseSettings)
			.. " or double-click adds one."
		else "Select an emitter to edit its gradient."

	local inspectorObjects: { GuiObject } =
		{ time, editor.timeLabel, editor.colorLabel, swatch, stopTitle, remove }
	for _, object in inspectorObjects do
		object.Visible = selected
	end

	if s and k then
		local points = s.document.source.channels.r.keys
		stopTitle.Text = "P" .. (table.find(points, k) or 1)
		local color = Gradient.at(s.document.source, table.find(points, k) or 1)

		remove.Active = s:isEditable() and #points > 1
		remove.Interactable = remove.Active
		local pointColor = Color3.new(color.r, color.g, color.b)
		Gui.paint(editor.chip, "BackgroundColor3", pointColor)
		Icons.color(editor.removeOutline, if remove.Active then Gui.colors.text else Gui.colors.muted)
		Icons.color(editor.removeMinus, if remove.Active then removeTint(pointColor) else Gui.colors.muted)

		swatch.Active, swatch.Interactable = s:isEditable(), s:isEditable()
		time.TextEditable, editor.hex.TextEditable = s:isEditable(), s:isEditable()
	end
end

-- Nothing is open, so there is nothing to draw.
local function clear(editor: Context.Context)
	local markers = editor.markers

	editor.paintedSource = nil
	editor.stopStrip.render({}, markers, {}, nil, false, nil, nil)

	for _, m in markers do
		m.Visible = false
	end

	for _, seg in editor.segments do
		seg.frame.Visible = false
	end
end

-- Creates the button of one more stop.
local function addStop(editor: Context.Context)
	local scope = editor.scope

	local button = Gui.button(editor.stopLayer, "", {
		Name = "ColorStop",
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		ZIndex = 8,
	})
	button:SetAttribute("PFXOwnHoverStroke", true)

	local visual = Gui.button(button, "", {
		Name = "Visual",
		Size = UDim2.fromOffset(14, 20),
		Position = UDim2.fromScale(0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		Active = false,
		Interactable = false,
		AutoButtonColor = false,
		ZIndex = 8,
	})

	local registry = require(script.Parent.Parent.Parent.editor.CommandRegistry).of(visual)

	if registry then
		registry:exclude(button, "Color stop", "Drag")
		registry:exclude(visual, "Color stop", "Drag")
	end

	visual:SetAttribute("PFXUserColor", true)
	local stroke = Gui.stroke(visual, Gui.tint("text", Gui.colors.text), 1)
	stroke.Name = "StopStroke"
	stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner

	local hovered, accented, selectedStop = false, false, false

	local function paint(nextHover: boolean?, keyId: string?)
		if nextHover ~= nil then
			hovered = nextHover
		end

		local id = keyId or button:GetAttribute("KeyId")
		local isSelected = editor.renderedSession ~= nil
			and type(id) == "string"
			and editor.renderedSession.selection[id] == true
		local wanted = isSelected or hovered
		if wanted ~= accented then
			accented = wanted
			Gui.paint(
				stroke,
				"Color",
				if accented then Gui.tint("accent", Gui.colors.accent) else Gui.tint("text", Gui.colors.text)
			)
		end

		if isSelected ~= selectedStop then
			selectedStop = isSelected
			stroke.Thickness = if isSelected then 1.5 else 1
		end
	end

	require(script.Parent.Parent.Tooltip).gestures(button, "Stop", "Color stop", scope, paint)
	table.insert(editor.markerPaint, paint)
	table.insert(editor.markers, button)
	editor.brightness(button, button)

	scope:track(button.InputBegan:Connect(function(event)
		editor.press(button, event)
	end))
end

-- Draws the ramp between the stops.
local function paintSegments(editor: Context.Context, source: any, keys: any)
	local stopColors = editor.stopColors

	for i, seg in editor.segments do
		seg.frame.Visible = i <= #keys + 1
		if not seg.frame.Visible then
			continue
		end

		local a = if i == 1 then 0 else keys[i - 1].t
		local b = if i > #keys then 1 else keys[i].t
		local left, right: Color3

		if a == b then
			-- Coincident stops retain their exact right/left hard-step sides.
			local first = Gradient.evaluate(source, a, "right")
			local last = Gradient.evaluate(source, b, "left")
			left, right = Color3.new(first.r, first.g, first.b), Color3.new(last.r, last.g, last.b)
		else
			-- A positive linear interval starts at the last stop at a and
			-- ends at the first at b. Outer intervals extend the endpoint.
			left = stopColors[math.max(1, i - 1)]
			right = stopColors[math.min(#keys, i)]
		end

		seg.frame.Position = UDim2.fromScale(a, 0)
		seg.frame.Size = UDim2.fromScale(b - a, 1)
		if seg.left ~= left or seg.right ~= right then
			seg.gradient.Color = ColorSequence.new(left, right)
			seg.left, seg.right = left, right
		end
	end
end

-- The time and hex fields keep what is being typed.
local function showFields(editor: Context.Context, s: any, k: any, keys: any)
	local time = editor.time
	local hex = editor.hex
	local timeDraft = editor.timeDraft
	local hexDraft = editor.hexDraft

	if not time:IsFocused() and not timeDraft.editing() and not timeDraft.retain() then
		time.Text = if k then Gui.number(k.t) else "--"
	end

	if not hex:IsFocused() and not hexDraft.editing() and not hexDraft.retain() then
		local p = if k then Gradient.at(s.document.source, table.find(keys, k) or 1) else nil
		hex.Text = if p then "#" .. Color3.new(p.r, p.g, p.b):ToHex() else "--"
	end
end

-- Creates render.
function Rendering.create(editor: Context.Context)
	local markers = editor.markers
	local segments = editor.segments
	local picker = editor.picker

	editor.render = function()
		if not editor.root.Visible then
			return
		end

		local ink = editor.axisColor()
		if ink ~= editor.axisInk then
			editor.axisInk = ink

			for _, label in editor.timeLabels do
				Gui.paint(label, "TextColor3", ink)
			end
		end

		if editor.hint and picker.palette then
			describeTrash(editor, picker.palette.trash)
		end

		local s, k = editor.active()
		if editor.timeOwner and editor.timeOwner ~= s then
			local previous, token = editor.timeOwner, editor.timeToken
			editor.timeOwner, editor.timeToken, editor.timeKey = nil, nil, nil

			if previous.operation and previous.operation.token == token then
				previous:cancel()
			end
		end

		if s and (editor.selectFirst or (s ~= editor.renderedSession and not k)) then
			local first = s.document.source.channels.r.keys[1]
			if first then
				editor.selectFirst = false
				s:select({ [first.id] = true }, first.id)
				k = first
			end
		end

		editor.rampLayout.render()
		editor.fitInspector()
		showSelectedStop(editor, s, k)

		editor.shelf.render()
		editor.renderedSession = s

		if
			picker.frame.Visible
			and (
				s ~= editor.pickerOwner
				or not s
				or s.epoch ~= editor.pickerEpoch
				or (
					editor.pickerToken ~= nil and (not s.operation or s.operation.token ~= editor.pickerToken)
				)
			)
		then
			picker.close(true)
		end

		if not s then
			clear(editor)

			return
		end

		local source = s.document.source
		local sourceChanged = source ~= editor.paintedSource
		local keys = source.channels.r.keys
		while #markers < #keys do
			addStop(editor)
		end

		while #segments < #keys + 1 do
			local strip =
				Gui.frame(editor.ramp, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Gui.colors.white })
			strip:SetAttribute("PFXUserColor", true)

			local gradient = Instance.new("UIGradient")
			gradient.Parent = strip
			table.insert(segments, { frame = strip, gradient = gradient })
		end

		for i, m in markers do
			if sourceChanged then
				m.Visible = i <= #keys
				if m.Visible then
					local key = keys[i]
					if m:GetAttribute("KeyId") ~= key.id then
						m:SetAttribute("KeyId", key.id)
					end

					local p = Gradient.at(source, i)
					local color = Color3.new(p.r, p.g, p.b)
					editor.stopColors[i] = color

					local visual = m:FindFirstChild("Visual") :: TextButton
					Gui.paint(visual, "BackgroundColor3", color)
				end
			end

			if i <= #keys then
				editor.markerPaint[i](nil, keys[i].id)
			end
		end

		editor.renderStops(keys, s)

		-- Selection, playback and layout updates keep the same authored source.
		-- Rebuild the authored colors only when the editor replaces that source.
		if sourceChanged then
			paintSegments(editor, source, keys)

			editor.paintedSource = source
		end

		showFields(editor, s, k, keys)
	end
end

return Rendering
